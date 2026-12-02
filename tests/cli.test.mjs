import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

function cli(args, input) {
  const processResult = spawnSync(process.execPath, ['bin/rollupround.mjs', ...args], {
    input, encoding: 'utf8', maxBuffer: 12_000_000,
  });
  assert.ifError(processResult.error);
  return { code: processResult.status, report: JSON.parse(processResult.stdout) };
}

const find = (items, id) => items.find(item => item.id === id)?.rounded;

test('regional emissions preserve pinned values and both hierarchies', () => {
  const { code, report } = cli(['examples/regional-emissions.json']);
  assert.equal(code, 0);
  const result = report.result;
  assert.equal(result.total, '4.7');
  assert.equal(find(result.rows, 'north'), '1.7');
  assert.equal(find(result.columns, 'energy'), '5.3');
  assert.equal(find(result.columns, 'offsets'), '-0.6');
  assert.equal(result.cells.find(c => c.row === 'north_a' && c.column === 'grid').rounded, '1.3');
  assert.equal(result.absolute_error, '0.36');
});

test('training seats can be solved from standard input', () => {
  const source = readFileSync('examples/training-places.json', 'utf8');
  const { code, report } = cli(['-'], source);
  assert.equal(code, 0);
  assert.equal(report.result.total, '4');
  assert.equal(find(report.result.rows, 'foundation'), '3');
  assert.equal(find(report.result.columns, 'electives'), '2');
});

test('the same monthly revision exposes the stability and accuracy tradeoff', () => {
  const fixture = 'examples/monthly-revision.json';
  const stable = cli([fixture]);
  assert.equal(stable.code, 0);
  assert.equal(stable.report.result.changed_cells, 0);
  assert.equal(stable.report.result.absolute_error, '2.4');
  const request = JSON.parse(readFileSync(fixture, 'utf8'));
  request.priority = 'accuracy';
  const accurate = cli(['-'], JSON.stringify(request));
  assert.equal(accurate.code, 0);
  assert.equal(accurate.report.result.changed_cells, 4);
  assert.equal(accurate.report.result.absolute_error, '1.6');
});

test('a valid but contradictory table is infeasible, and malformed JSON is invalid', () => {
  const failure = cli(['examples/locked-conflict.json']);
  assert.equal(failure.code, 1);
  assert.equal(failure.report.status, 'infeasible');
  assert.equal(failure.report.conflict.attempts[0].deficit_units, 1);
  const invalid = cli(['-'], '{"version":1,"version":1}');
  assert.equal(invalid.code, 2);
  assert.equal(invalid.report.status, 'invalid');
});
