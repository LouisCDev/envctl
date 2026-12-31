import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { checkCapacity, createInput, environmentOf, executionName, MAX_CODE_BYTES, parseTtl, validateName } from '../src/core.mjs';
import { handler } from '../app/index.cjs';

test('names are restricted', () => {
  assert.equal(validateName('pr-12'), 'pr-12');
  for (const bad of ['', 'A', '1a', 'a_b', 'a'.repeat(22), '../x']) assert.throws(() => validateName(bad), bad);
});

test('every environment expires within four hours', () => {
  assert.equal(parseTtl(), 60);
  for (const bad of ['0', '241', '1.5', 'forever']) assert.throws(() => parseTtl(bad), bad);
});

test('input is prefixed and sized', () => {
  const input = createInput({ name: 'demo', ttl: '10', code: 'x', commit: '', boundary: 'b' });
  assert.equal(input.stack, 'envctl-env-demo');
  assert.equal(input.ttlSeconds, 600);
  assert.equal(input.commit, 'local');
  assert.throws(() => createInput({ name: 'demo', code: 'x'.repeat(MAX_CODE_BYTES + 1), commit: '' }));
});

test('the preview app fits in the template', () => {
  assert.ok(readFileSync(new URL('../app/index.cjs', import.meta.url)).length <= MAX_CODE_BYTES);
});

test('capacity counts other environments, not repeat runs', () => {
  const runs = ['a', 'b', 'c'].map((n) => executionName(n, 1));
  assert.equal(environmentOf(runs[0]), 'a');
  assert.doesNotThrow(() => checkCapacity('a', runs));
  assert.throws(() => checkCapacity('d', runs));
});

test('the preview page escapes values', async () => {
  process.env.ENV_NAME = '<script>';
  assert.ok(!(await handler()).body.includes('<script>'));
});
