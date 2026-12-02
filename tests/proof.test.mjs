import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import { run_request, verify_report } from '../dist/engine.js';

const read = name => readFileSync(new URL(`../examples/${name}.json`, import.meta.url), 'utf8');
const solved = request => JSON.parse(run_request(request));
const verify = (request, report) => JSON.parse(verify_report(request, JSON.stringify(report)));

test('all shipped examples have a verifiable report', () => {
  for (const name of ['regional-emissions', 'training-places', 'monthly-revision', 'locked-conflict']) {
    const source = read(name);
    const report = solved(source);
    const check = verify(source, report);
    assert.equal(check.status, 'verified', JSON.stringify(check));
    assert.equal(check.verified, report.status);
  }
});

test('feasible reports reject an altered value or an inadmissible potential', () => {
  const source = read('monthly-revision');
  const report = solved(source);
  const totals = structuredClone(report);
  totals.result.rows[0].rounded = '999';
  assert.equal(verify(source, totals).status, 'invalid');
  const labels = structuredClone(report);
  labels.result.dual.find(label => label.vertex === 'rows/team_a').first = '999999999999999999';
  assert.equal(verify(source, labels).path, '/result/dual');
  const anotherRequest = JSON.parse(source);
  anotherRequest.cells[0].value = '0.61';
  assert.equal(verify(JSON.stringify(anotherRequest), report).status, 'invalid');
});

test('no-solution proof validates both its cut and its feasible partial path', () => {
  const source = read('locked-conflict');
  const report = solved(source);
  const attempt = report.conflict.attempts[0];
  assert.equal(attempt.cut.capacity, attempt.routed_units);
  assert.ok(attempt.cut.crossing.some(edge => edge.from === 'columns/day'));
  const changedFlow = structuredClone(report);
  changedFlow.conflict.attempts[0].cut.partial_flow[0] = 1;
  assert.equal(verify(source, changedFlow).status, 'invalid');
  const changedCut = structuredClone(report);
  changedCut.conflict.attempts[0].cut.source_side.push('demand');
  assert.equal(verify(source, changedCut).status, 'invalid');
});

test('fallback gate verifies why the preferred total could not be used', () => {
  const request = {
    version: 1, step: '1', total_policy: 'nearest_feasible',
    rows: [{ id: 'a' }], columns: [{ id: 'b' }],
    cells: [{ row: 'a', column: 'b', value: '0.6', locked: '0' }],
  };
  const raw = JSON.stringify(request);
  const report = solved(raw);
  assert.equal(report.result.total, '0');
  assert.equal(report.result.preferred_failure.total, '1');
  assert.equal(verify(raw, report).status, 'verified');
  report.result.preferred_failure = null;
  assert.equal(verify(raw, report).status, 'invalid');
});

test('CLI can verify an archived report from stdin', () => {
  const file = 'examples/regional-emissions.json';
  const source = read('regional-emissions');
  const verifyProcess = spawnSync(process.execPath, ['bin/rollupround.mjs', '--verify', file, '-'], {
    input: run_request(source), encoding: 'utf8',
  });
  assert.ifError(verifyProcess.error);
  assert.equal(verifyProcess.status, 0, verifyProcess.stderr);
  assert.equal(JSON.parse(verifyProcess.stdout).status, 'verified');
});
