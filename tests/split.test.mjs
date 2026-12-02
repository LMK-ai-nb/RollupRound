import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { run_request, run_reissue, check_reissue } from '../dist/engine.js';

const load = name => readFileSync('examples/reissue/split-' + name + '.json', 'utf8');
const oldSource = load('old');
const oldReport = run_request(oldSource);
const currentSource = load('current');
const crossLinks = load('links');

test('cross-axis split balances the old step units and independently verifies the dossier', () => {
  const raw = run_reissue(oldSource, oldReport, currentSource, crossLinks);
  const result = JSON.parse(raw);
  assert.equal(result.status, 'reissued', raw);
  assert.equal(result.lineage.counts.split, 1);
  assert.deepEqual(result.lineage.carried.map(cell => [cell.row, cell.column, cell.previous]), [
    ['north', 'day', '53'], ['north', 'eve', '17'], ['south', 'day', '26'], ['south', 'eve', '9'],
  ]);
  assert.deepEqual(result.lineage.carried.map(cell => cell.from[0].allocated), ['53', '17', '26', '9']);
  assert.equal(result.outcome.result.total, '105');
  assert.equal(result.outcome.result.changed_cells, 0);
  assert.equal(JSON.parse(check_reissue(oldSource, oldReport, currentSource, crossLinks, raw)).status, 'verified');

  const permuted = JSON.parse(crossLinks);
  permuted.rows[0].split.reverse();
  permuted.columns[0].split.reverse();
  assert.deepEqual(JSON.parse(run_reissue(oldSource, oldReport, currentSource, JSON.stringify(permuted))), result);
  result.lineage.carried[0].from[0].allocated = '54';
  assert.equal(JSON.parse(check_reissue(oldSource, oldReport, currentSource, crossLinks, JSON.stringify(result))).path, '/reissue/lineage');
});

test('split maps reject fractions, duplicate targets, ambiguous entries, and absent cells', () => {
  const apply = (links, request = currentSource) => JSON.parse(run_reissue(oldSource, oldReport, request, links));
  for (const weight of ['0', '-1', '1.25', '1.0000000000000001', '10000', '1e0']) {
    const raw = crossLinks.replace('"weight": 2', '"weight": ' + weight);
    assert.equal(apply(raw).status, 'invalid', raw);
  }
  const duplicate = JSON.parse(crossLinks);
  duplicate.rows[0].split[1].to = 'north';
  assert.equal(apply(JSON.stringify(duplicate)).status, 'invalid');
  const simultaneous = JSON.parse(crossLinks);
  simultaneous.rows[0].to = null;
  assert.equal(apply(JSON.stringify(simultaneous)).status, 'invalid');
  const missing = JSON.parse(currentSource);
  missing.cells.pop();
  assert.equal(apply(crossLinks, JSON.stringify(missing)).path, '/links');
});

test('the previous reporting step governs the baseline even after a new step', () => {
  const oldRequest = { ...JSON.parse(oldSource), cells: [{ row: 'old_site', column: 'all_service', value: '5' }] };
  const input = JSON.stringify(oldRequest);
  const request = JSON.parse(currentSource);
  request.step = '0.1';
  request.columns = [{ id: 'all_service' }];
  request.cells = request.rows.slice(1).map(({ id: row }) => ({ row, column: 'all_service', value: '2.5' }));
  const mapping = { version: 1, rows: [{ from: 'old_site', split: [{ to: 'north', weight: 1 }, { to: 'south', weight: 1 }] }] };
  const result = JSON.parse(run_reissue(input, run_request(input), JSON.stringify(request), JSON.stringify(mapping)));
  assert.equal(result.status, 'reissued');
  assert.deepEqual(result.lineage.carried.map(c => c.previous), ['3', '2']);
  assert.equal(result.outcome.result.total, '5');
  assert.equal(result.outcome.result.changed_cells, 2);
});

function decimal(ticks) {
  const sign = ticks < 0n ? '-' : '';
  const magnitude = ticks < 0n ? -ticks : ticks;
  const whole = magnitude / 1_000_000_000n;
  const tail = String(magnitude % 1_000_000_000n).padStart(9, '0').replace(/0+$/, '');
  return sign + String(whole) + (tail ? '.' + tail : '');
}

function directBigIntSplit(amount, rowWeights, colWeights) {
  const capacity = values => BigInt(values.reduce((a, b) => a + b, 0));
  const divisor = capacity(rowWeights) * capacity(colWeights);
  const magnitude = amount < 0n ? -amount : amount;
  const desired = rowWeights.flatMap(r => colWeights.map(c => magnitude * BigInt(r) * BigInt(c)));
  const units = desired.map(n => n / divisor);
  const order = desired.map((_, i) => i).sort((a, b) => {
    const diff = desired[b] % divisor - desired[a] % divisor;
    return diff < 0n ? -1 : diff > 0n ? 1 : a - b;
  });
  const spare = magnitude - units.reduce((a, b) => a + b, 0n);
  for (let i = 0; i < Number(spare); i++) units[order[i]] += 1n;
  return units.map(u => amount < 0n ? -u : u);
}

test('96 exact cross-axis instances match an independent BigInt allocation', () => {
  let seed = 973186;
  function next(bound) {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed % bound;
  }
  for (let index = 0; index < 96; index++) {
    const edge = index % 8 === 0;
    const wide = [9985, ...Array(15).fill(1)];
    const rowWeights = index === 0 ? wide : edge ? [9999, 1] : Array.from({ length: 2 + next(6) }, () => 1 + next(511));
    const colWeights = index === 0 ? wide : edge ? [9997, 3] : Array.from({ length: 2 + next(5) }, () => 1 + next(511));
    const magnitude = edge ? 999_999_999_999_999n : BigInt(next(9_000_000));
    const amount = index % 2 ? magnitude : -magnitude;
    const expected = directBigIntSplit(amount, rowWeights, colWeights);
    const rowIds = rowWeights.map((_, i) => 'r' + String(i).padStart(2, '0'));
    const colIds = colWeights.map((_, i) => 'c' + String(i).padStart(2, '0'));
    const tree = (root, ids) => [{ id: root }, ...ids.map(id => ({ id, parent: root }))];
    const step = '0.000000001';
    const source = JSON.stringify({
      ...JSON.parse(oldSource),
      step,
      cells: [{ row: 'old_site', column: 'all_service', value: decimal(amount) }],
    });
    const destination = JSON.stringify({
      version: 1, step, rows: tree('rows', rowIds), columns: tree('columns', colIds),
      cells: rowIds.flatMap((row, i) => colIds.map((column, j) => ({
        row, column, value: decimal(expected[i * colIds.length + j]),
      }))),
    });
    const links = JSON.stringify({
      version: 1,
      rows: [{ from: 'old_site', split: rowIds.map((to, i) => ({ to, weight: rowWeights[i] })) }],
      columns: [{ from: 'all_service', split: colIds.map((to, i) => ({ to, weight: colWeights[i] })) }],
    });
    const issue = run_request(source);
    const reply = run_reissue(source, issue, destination, links);
    const result = JSON.parse(reply);
    assert.equal(result.status, 'reissued', reply);
    assert.deepEqual(result.lineage.carried.map(c => c.previous), expected.map(decimal));
    assert.equal(result.outcome.result.total, decimal(amount));
    assert.equal(JSON.parse(check_reissue(source, issue, destination, links, reply)).status, 'verified');
  }
});
