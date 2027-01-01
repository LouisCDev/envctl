#!/usr/bin/env node
// envctl up <name> [ttl-minutes] | down <name> | list
import { readFileSync } from 'node:fs';
import { CloudFormationClient, DescribeStacksCommand } from '@aws-sdk/client-cloudformation';
import { ListExecutionsCommand, SFNClient, StartExecutionCommand, StopExecutionCommand } from '@aws-sdk/client-sfn';
import { checkCapacity, createInput, environmentOf, executionName, PREFIX, validateName } from './core.mjs';

const { ENVCTL_STATE_MACHINE_ARN: machine, ENVCTL_BOUNDARY_ARN: boundary, GITHUB_SHA } = process.env;
if (!machine) throw new Error('Set ENVCTL_STATE_MACHINE_ARN and ENVCTL_BOUNDARY_ARN (see README)');
const region = machine.split(':')[3];
const sfn = new SFNClient({ region });
const cfn = new CloudFormationClient({ region });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const running = async () => (await sfn.send(new ListExecutionsCommand({ stateMachineArn: machine, statusFilter: 'RUNNING' }))).executions;
const stack = async (name) => {
  try {
    return (await cfn.send(new DescribeStacksCommand({ StackName: PREFIX + name }))).Stacks[0];
  } catch (error) {
    if (/does not exist/.test(error.message)) return undefined;
    throw error;
  }
};
const output = (s, key) => s?.Outputs?.find((o) => o.OutputKey === key)?.OutputValue;

// Stopping the previous run cancels its pending deletion before a new one starts.
async function stopRuns(name) {
  for (const e of (await running()).filter((x) => environmentOf(x.name) === name)) {
    await sfn.send(new StopExecutionCommand({ executionArn: e.executionArn, cause: 'replaced' }));
  }
}

const start = (name, input) => sfn.send(new StartExecutionCommand({ stateMachineArn: machine, name: executionName(name), input: JSON.stringify(input) }));

const [command, name, ttl] = process.argv.slice(2);
if (command === 'up') {
  const code = readFileSync(new URL('../app/index.cjs', import.meta.url), 'utf8');
  const input = createInput({ name, ttl, code, commit: GITHUB_SHA ?? '', boundary });
  checkCapacity(name, (await running()).map((e) => e.name));
  await stopRuns(name);
  await start(name, input);
  for (let i = 0; i < 60; i += 1) {
    await sleep(5000);
    const s = await stack(name);
    if (output(s, 'Commit') === input.commit && /^(CREATE|UPDATE)_COMPLETE$/.test(s.StackStatus)) {
      // A complete stack only means the resources exist, so call the app before reporting success
      const url = output(s, 'Url');
      const { status } = await fetch(url, { signal: AbortSignal.timeout(15000) });
      if (status >= 500) throw new Error(`Environment deployed but the app returns HTTP ${status}: ${url}`);
      console.log(url);
      process.exit(0);
    }
    if (/FAILED|ROLLBACK/.test(s?.StackStatus ?? '')) throw new Error(`Environment failed: ${s.StackStatus}`);
  }
  throw new Error('Timed out waiting for the environment');
} else if (command === 'down') {
  await stopRuns(validateName(name));
  await start(name, { action: 'down', stack: PREFIX + name });
  console.log(`Deleting ${name}`);
} else if (command === 'list') {
  const names = [...new Set((await running()).map((e) => environmentOf(e.name)))];
  for (const n of names) {
    const s = await stack(n);
    console.log([n, s?.StackStatus ?? 'creating', output(s, 'Url') ?? ''].join('  '));
  }
  if (!names.length) console.log('No environments');
} else {
  console.log('Usage: envctl up <name> [ttl-minutes] | down <name> | list');
  process.exitCode = 1;
}
