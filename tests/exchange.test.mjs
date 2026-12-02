import assert from 'node:assert/strict';
import test from 'node:test';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { run_request, run_csv } from '../dist/engine.js';

const file = 'examples/regional-emissions.json';
const source = readFileSync(file, 'utf8');
const solve = run_request(source);

test('CSV roundtrips exact negative values and every requested section', () => {
  const details = JSON.parse(run_csv(source, solve, 'cells'));
  assert.equal(details.status, 'csv');
  assert.match(details.content, /^"row","column","raw","rounded","change","locked","previous","changed_from_previous"\r\n/);
  assert.ok(details.content.includes('"north_a","credit","-0.09","-0.1","-0.01"'));
  const rows = JSON.parse(run_csv(source, solve, 'rows'));
  assert.ok(rows.content.includes('"north","regions","1.7","1.7","1.7","1.7","true"'));
  const columns = JSON.parse(run_csv(source, solve, 'columns'));
  assert.ok(columns.content.includes('"offsets","sources","-0.58","-0.6"'));
});

test('CSV export rejects altered and infeasible reports', () => {
  const changed = JSON.parse(solve);
  changed.result.total = '5';
  assert.equal(JSON.parse(run_csv(source, JSON.stringify(changed), 'cells')).status, 'invalid');
  const conflict = readFileSync('examples/locked-conflict.json', 'utf8');
  assert.equal(JSON.parse(run_csv(conflict, run_request(conflict), 'rows')).path, '/status');
});

test('CLI emits the CSV itself rather than a JSON wrapper', () => {
  const outcome = spawnSync(process.execPath, ['bin/rollupround.mjs', '--csv', 'columns', file, '-'], {
    input: solve, encoding: 'utf8',
  });
  assert.ifError(outcome.error);
  assert.equal(outcome.status, 0, outcome.stderr);
  assert.match(outcome.stdout, /^"id","parent","raw","rounded"/);
});
