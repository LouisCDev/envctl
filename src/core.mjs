// Input rules, separate from AWS calls so they can be tested directly.
export const PREFIX = 'envctl-env-';
export const MAX_ENVIRONMENTS = 3;
export const MAX_TTL_MINUTES = 240;
export const MAX_CODE_BYTES = 4096; // CloudFormation parameter limit

export function validateName(name) {
  if (!/^[a-z][a-z0-9-]{0,20}$/.test(name ?? '')) throw new Error('Name: lowercase letters, digits and dashes, 21 characters at most');
  return name;
}

export function parseTtl(value = '60') {
  const minutes = Number(value);
  if (!Number.isInteger(minutes) || minutes < 5 || minutes > MAX_TTL_MINUTES) {
    throw new Error(`TTL must be 5 to ${MAX_TTL_MINUTES} minutes`);
  }
  return minutes;
}

export function createInput({ name, ttl, code, commit, boundary }) {
  if (Buffer.byteLength(code) > MAX_CODE_BYTES) throw new Error(`App code must be at most ${MAX_CODE_BYTES} bytes`);
  return { action: 'up', stack: PREFIX + validateName(name), ttlSeconds: parseTtl(ttl) * 60, code, commit: commit.slice(0, 40) || 'local', boundary };
}

/** Executions are named <env>--<timestamp> so they can be matched back to an environment. */
export const executionName = (name, now = Date.now()) => `${name}--${now}`;
export const environmentOf = (execution) => execution.split('--')[0];

export function checkCapacity(name, running) {
  const others = new Set(running.map(environmentOf));
  others.delete(name);
  if (others.size >= MAX_ENVIRONMENTS) throw new Error(`Limit of ${MAX_ENVIRONMENTS} environments reached: ${[...others].join(', ')}`);
}
