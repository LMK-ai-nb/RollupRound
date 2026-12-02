import { run_request, verify_report } from './engine.js';

self.onmessage = ({ data: { source, answer } }) => {
  try {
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
