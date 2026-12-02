import { createInterface } from 'node:readline';
import { run_request, verify_report } from '../dist/engine.js';

const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
for await (const line of input) {
  const { request, summary } = JSON.parse(line);
  const source = JSON.stringify(request);
  const started = performance.now();
  const answer = run_request(source);
  const solveMs = performance.now() - started;
  const report = JSON.parse(answer);
  const checkStarted = performance.now();
  const verdict = report.status === 'invalid' ? null : JSON.parse(verify_report(source, answer)).status;
  const verifyMs = performance.now() - checkStarted;
  const payload = summary && report.status === 'rounded' ? {
    status: report.status,
    result: {
      total: report.result.total,
      cells: report.result.cells.length,
      absolute_error: report.result.absolute_error,
    },
  } : report;
  process.stdout.write(JSON.stringify({ report: payload, verdict, solveMs, verifyMs }) + '\n');
}
