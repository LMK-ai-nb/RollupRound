import { readFile, stat } from 'node:fs/promises';
import { run_request, verify_report } from '../dist/engine.js';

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

async function readText(path) {
  return new TextDecoder('utf-8', { fatal: true }).decode(await readInput(path));
}

const usage = 'Usage: node bin/rollupround.mjs REQUEST.json|-\n'
  + '       node bin/rollupround.mjs --verify REQUEST.json ANSWER.json';
const args = process.argv.slice(2);
if (args.length === 1 && ['--help', '-h'].includes(args[0])) {
  console.log(usage);
} else {
  try {
    let result;
    if (args.length === 3 && args[0] === '--verify') {
      if (args[1] === '-' && args[2] === '-') throw new Error('Only one input can be read from stdin.');
      const source = await readText(args[1]);
      const answer = await readText(args[2]);
      result = JSON.parse(verify_report(source, answer));
    } else if (args.length === 1 && args[0] !== '--verify') {
      result = JSON.parse(run_request(await readText(args[0])));
    } else {
      throw new Error(usage);
    }
    console.log(JSON.stringify(result, null, 2));
    const codes = { rounded: 0, infeasible: 1, verified: 0, invalid: 2 };
    process.exitCode = codes[result.status] ?? 2;
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
