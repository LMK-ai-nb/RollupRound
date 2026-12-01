import { readFile, stat } from 'node:fs/promises';
import { run_request } from '../dist/engine.js';

const maxBytes = 8_000_000;

async function readInput(path) {
  if (path !== '-') {
    const info = await stat(path);
    if (!info.isFile() || info.size > maxBytes) throw new Error('Expected a JSON file up to 8 MB.');
    const data = await readFile(path);
    if (data.length > maxBytes) throw new Error('Input grew beyond 8 MB.');
    return data;
  }
  const chunks = [];
  let length = 0;
  for await (const chunk of process.stdin) {
    length += chunk.length;
    if (length > maxBytes) throw new Error('Standard input exceeds 8 MB.');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, length);
}

const args = process.argv.slice(2);
if (args.length === 1 && ['--help', '-h'].includes(args[0])) {
  console.log('Usage: node bin/rollupround.mjs REQUEST.json|-');
} else {
  try {
    if (args.length !== 1) throw new Error('Pass one request path or - for standard input.');
    const input = new TextDecoder('utf-8', { fatal: true }).decode(await readInput(args[0]));
    const result = JSON.parse(run_request(input));
    console.log(JSON.stringify(result, null, 2));
    process.exitCode = result.status === 'rounded' ? 0 : result.status === 'infeasible' ? 1 : 2;
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
