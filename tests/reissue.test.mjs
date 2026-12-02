import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import { run_request, run_reissue, check_reissue } from '../dist/engine.js';

const earlier = 'examples/regional-emissions.json';
const current = 'examples/reissue/current.json';
const mapping = 'examples/reissue/links.json';
const read = path => readFileSync(path, 'utf8');
const previous = read(earlier);
const previousReport = run_request(previous);
const newSource = read(current);
const links = read(mapping);

test('a renamed, merged, and retired hierarchy feeds a verifiable revision', () => {
  const raw = run_reissue(previous, previousReport, newSource, links);
  const answer = JSON.parse(raw);
  assert.equal(answer.status, 'reissued', raw);
  assert.deepEqual(answer.lineage.counts, { carried: 6, merged: 3, retired: 2, added: 1 });
  const combined = answer.lineage.carried.find(cell => cell.row === 'north_combined' && cell.column === 'electricity');
  assert.equal(combined.previous, '1.5');
  assert.deepEqual(combined.from.map(c => c.row).sort(), ['north_a', 'north_b']);
  assert.ok(answer.lineage.retired.every(c => c.row === 'south_b'));
  assert.equal(answer.outcome.status, 'rounded');
  assert.equal(answer.outcome.result.total, '3.4');
  assert.equal(answer.outcome.result.changed_cells, 0);
  assert.equal(answer.outcome.result.priority, 'stability');
  assert.equal(JSON.parse(check_reissue(previous, previousReport, newSource, links, raw)).status, 'verified');
});

test('a missing leaf mapping and altered carry evidence are rejected', () => {
  const brokenMap = JSON.parse(links);
  brokenMap.columns = [];
  assert.equal(JSON.parse(run_reissue(previous, previousReport, newSource, JSON.stringify(brokenMap))).path, '/links');
  const issued = JSON.parse(previousReport);
  issued.result.cells[0].rounded = '0';
  assert.equal(JSON.parse(run_reissue(previous, JSON.stringify(issued), newSource, links)).status, 'invalid');
  const tampered = JSON.parse(run_reissue(previous, previousReport, newSource, links));
  tampered.lineage.counts.merged = 10;
  assert.equal(JSON.parse(check_reissue(previous, previousReport, newSource, links, JSON.stringify(tampered))).path, '/reissue/lineage');
});

test('CLI reissues a report using a prior result supplied over stdin', () => {
  const argv = ['bin/rollupround.mjs', '--reissue', earlier, '-', current, mapping];
  const result = spawnSync(process.execPath, argv, { input: previousReport, encoding: 'utf8' });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr + result.stdout);
  assert.equal(JSON.parse(result.stdout).outcome.result.total, '3.4');
});
