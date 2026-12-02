import { readFile, stat } from 'node:fs/promises';
import { run_request, verify_report, run_csv, run_reissue, check_reissue } from '../dist/engine.js';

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

async function readDocuments(paths) {
  if (paths.filter(path => path === '-').length > 1) throw new Error('Only one input can be read from stdin.');
  return Promise.all(paths.map(readText));
}

const usage = 'Usage: node bin/rollupround.mjs REQUEST.json|-\n'
  + '       node bin/rollupround.mjs --verify REQUEST.json ANSWER.json\n'
  + '       node bin/rollupround.mjs --csv cells|rows|columns REQUEST.json ANSWER.json\n'
  + '       node bin/rollupround.mjs --reissue OLD-REQUEST OLD-REPORT NEW-REQUEST LINKS\n'
  + '       node bin/rollupround.mjs --verify-reissue OLD-REQUEST OLD-REPORT NEW-REQUEST LINKS RECORD';
const args = process.argv.slice(2);
if (args.length === 1 && ['--help', '-h'].includes(args[0])) {
  console.log(usage);
} else {
  try {
    let result;
    const verify = args.length === 3 && args[0] === '--verify';
    const exportCsv = args.length === 4 && args[0] === '--csv';
    if (verify || exportCsv) {
      const [source, answer] = await readDocuments(args.slice(-2));
      result = JSON.parse(exportCsv ? run_csv(source, answer, args[1]) : verify_report(source, answer));
    } else if (args.length === 5 && args[0] === '--reissue') {
      result = JSON.parse(run_reissue(...await readDocuments(args.slice(1))));
    } else if (args.length === 6 && args[0] === '--verify-reissue') {
      result = JSON.parse(check_reissue(...await readDocuments(args.slice(1))));
    } else if (args.length === 1 && (args[0] === '-' || !args[0].startsWith('--'))) {
      result = JSON.parse(run_request(await readText(args[0])));
    } else {
      throw new Error(usage);
    }
    if (result.status === 'csv') process.stdout.write(result.content);
    else console.log(JSON.stringify(result, null, result.status === 'reissued' ? 0 : 2));
    const codes = { rounded: 0, infeasible: 1, verified: 0, csv: 0, invalid: 2 };
    process.exitCode = codes[result.status === 'reissued' ? result.outcome.status : result.status] ?? 2;
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
