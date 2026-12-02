import { run_request, verify_report, run_csv, run_reissue, check_reissue } from './engine.js';

function revision(inputs, answer) {
  const args = [inputs.oldSource, inputs.oldAnswer, inputs.newSource, inputs.mapping];
  const raw = answer ?? run_reissue(...args);
  const record = JSON.parse(raw);
  if (answer === undefined && record.status === 'invalid') return { error: record };
  const verdict = JSON.parse(check_reissue(...args, raw));
  return verdict.status === 'verified' ? { record } : { error: verdict };
}

self.onmessage = ({ data: { source, answer, section, mode, inputs } }) => {
  try {
    if (mode === 'reissue') {
      self.postMessage(revision(inputs, answer));
      return;
    }
    if (mode === 'old-example') {
      const report = run_request(source);
      const verified = JSON.parse(verify_report(source, report));
      if (verified.status !== 'verified') self.postMessage({ error: verified });
      else if (verified.verified !== 'rounded') self.postMessage({ error: { message: '示例旧表没有可发布的结果。' } });
      else self.postMessage({ answer: report });
      return;
    }
    if (section) {
      const csv = JSON.parse(run_csv(source, answer, section));
      self.postMessage(csv.status === 'csv' ? { csv: csv.content } : { error: csv });
      return;
    }
    const report = JSON.parse(answer ?? run_request(source));
    if (answer === undefined && report.status === 'invalid') {
      self.postMessage({ error: report });
      return;
    }
    const verdict = JSON.parse(verify_report(source, answer ?? JSON.stringify(report)));
    self.postMessage(verdict.status === 'verified' ? { report } : { error: verdict });
  } catch (error) {
    self.postMessage({ error: { message: error.message } });
  }
};
