import { element, metricList, dataTable, showFailure, readLocal, download } from './ui.js';

const byId = id => document.getElementById(id);
const selector = byId('revision-document');
const editor = byId('revision-editor');
const status = byId('status');
const result = byId('result');
const labels = {
  oldSource: '旧请求', oldAnswer: '旧发布报告', newSource: '新请求', mapping: '映射',
};
const drafts = { oldSource: '', oldAnswer: '', newSource: '', mapping: '' };
const samplePaths = {
  split: ['reissue/split-old.json', 'reissue/split-current.json', 'reissue/split-links.json'],
  merge: ['regional-emissions.json', 'reissue/current.json', 'reissue/links.json'],
};
let active = null;
let shown = null;

function notice(message, error = false) {
  status.textContent = message;
  status.classList.toggle('error', error);
}

function controls() {
  const busy = active !== null;
  const ready = Object.values(drafts).every(value => value.trim());
  for (const id of ['revision-example', 'revision-load-example', 'revision-document', 'revision-editor', 'revision-load']) {
    byId(id).disabled = busy;
  }
  byId('revision-run').disabled = busy || !ready;
  byId('revision-verify').disabled = busy || !ready;
  byId('revision-cancel').disabled = !busy;
  byId('revision-export').disabled = shown === null;
  byId('revision-csv').disabled = busy || shown?.record.outcome.status !== 'rounded';
  const note = byId('result-note');
  note.hidden = shown === null || Object.keys(drafts).every(name => drafts[name] === shown.inputs[name]);
  note.textContent = note.hidden ? '' : '当前输入已变更，下方保留上一份重编记录。';
}

function begin(message) {
  if (active) return null;
  const job = { abort: new AbortController(), worker: null };
  active = job;
  notice(message);
  controls();
  return job;
}

function finish(job) {
  if (active !== job) return false;
  active = null;
  job.abort.abort();
  job.worker?.terminate();
  controls();
  return true;
}

function failure(job, error) {
  if (finish(job)) notice(error.message, true);
}

function send(job, payload, success) {
  if (active !== job) return;
  try {
    const worker = new Worker('./worker.js', { type: 'module' });
    job.worker = worker;
    worker.onmessage = ({ data }) => {
      if (!finish(job)) return;
      if (data.error) {
        const prefix = data.error.path ? data.error.path + ' · ' : '';
        notice(prefix + data.error.message, true);
      } else {
        success(data);
        controls();
      }
    };
    worker.onerror = event => {
      event.preventDefault();
      failure(job, new Error('计算线程启动失败，请重试。'));
    };
    worker.postMessage(payload);
  } catch (error) {
    failure(job, error);
  }
}

async function loadExample() {
  const paths = samplePaths[byId('revision-example').value];
  if (!paths) return;
  const job = begin('正在载入示例');
  if (!job) return;
  try {
    const [oldSource, newSource, mapping] = await Promise.all(paths.map(async path => {
      const response = await fetch('./examples/' + path, { signal: job.abort.signal });
      if (!response.ok) throw new Error('示例载入失败。');
      return response.text();
    }));
    send(job, { mode: 'old-example', source: oldSource }, ({ answer }) => {
      Object.assign(drafts, { oldSource, newSource, mapping, oldAnswer: answer });
      selector.value = 'mapping';
      editor.value = mapping;
      notice('示例与旧报告已载入');
    });
  } catch (error) {
    failure(job, error);
  }
}

function render(record) {
  const { counts, carried, retired, added } = record.lineage;
  const metrics = [
    ['接续格', counts.carried, 'revision-carried'],
    ['拆分的旧格', counts.split ?? 0, 'revision-split'],
    ['合并格', counts.merged], ['退役格', counts.retired], ['新增格', counts.added],
  ];
  const rounded = record.outcome.status === 'rounded' ? record.outcome.result : null;
  if (rounded) {
    metrics.unshift(['新总计', rounded.total, 'revision-total'], [
      '改动接续值', rounded.changed_cells + ' / ' + rounded.previous_cells, 'revision-changed',
    ]);
  }
  result.replaceChildren(metricList(metrics));
  const changeByCell = new Map((rounded?.cells ?? []).map(cell => [cell.row + '/' + cell.column, cell.rounded]));
  const detail = element('section');
  detail.append(element('h3', '逐格接续'));
  detail.append(dataTable(['新坐标', '接续值', '发布值', '旧来源'], carried.slice(0, 120).map(cell => {
    const coordinate = cell.row + '/' + cell.column;
    const sources = cell.from.slice(0, 8).map(old => {
      const coordinate = old.row + '/' + old.column;
      return old.allocated === undefined
        ? coordinate + ' ' + old.rounded
        : coordinate + ' 分得 ' + old.allocated + '（原 ' + old.rounded + '）';
    });
    if (cell.from.length > 8) sources.push('共 ' + cell.from.length + ' 项，详见导出记录');
    return [coordinate, cell.previous, changeByCell.get(coordinate) ?? '—', sources.join('、')];
  })));
  if (carried.length > 120) detail.append(element('p', '已显示前 120 格，完整来源可导出。'));
  result.append(detail);
  for (const [name, items] of [['退役格', retired], ['新增格', added]]) {
    if (!items.length) continue;
    const section = element('section');
    section.append(element('h3', name));
    section.append(dataTable(['坐标', '值'], items.slice(0, 120).map(cell => {
      const coordinate = cell.row + '/' + cell.column;
      return [coordinate, cell.rounded ?? changeByCell.get(coordinate) ?? '—'];
    })));
    result.append(section);
  }
  if (!rounded) showFailure(record.outcome.conflict.attempts, result);
}

function reissue(job, inputs, answer) {
  send(job, { mode: 'reissue', inputs, answer }, ({ record }) => {
    shown = { inputs, record };
    render(record);
    notice(record.outcome.status === 'rounded' ? '重编结果已复核' : '新表无可行结果，缺口已复核');
  });
}

function selectedFile(input, message, use) {
  input.onchange = async () => {
    const file = input.files[0];
    input.value = '';
    if (!file) return;
    const job = begin(message);
    if (!job) return;
    try {
      const text = await readLocal(file);
      if (active === job) use(job, text);
    } catch (error) {
      failure(job, error);
    }
  };
}

selector.onchange = () => { editor.value = drafts[selector.value]; };
editor.oninput = () => {
  drafts[selector.value] = editor.value;
  notice(labels[selector.value] + '已编辑');
  controls();
};
byId('revision-load-example').onclick = () => void loadExample();
byId('revision-run').onclick = () => {
  const job = begin('正在重编并复核');
  if (job) reissue(job, { ...drafts });
};
byId('revision-cancel').onclick = () => {
  if (active && finish(active)) notice('已停止本次操作');
};
byId('revision-load').onclick = () => byId('revision-input-file').click();
byId('revision-verify').onclick = () => byId('revision-report-file').click();
selectedFile(byId('revision-input-file'), '正在读取文件', (job, text) => {
  drafts[selector.value] = text;
  editor.value = text;
  if (finish(job)) notice(labels[selector.value] + '已载入');
});
selectedFile(byId('revision-report-file'), '正在复核记录', (job, text) => reissue(job, { ...drafts }, text));
byId('revision-export').onclick = () => {
  if (shown) download(JSON.stringify(shown.record) + '\n', 'application/json', 'rollupround-reissue.json');
};
byId('revision-csv').onclick = () => {
  if (shown?.record.outcome.status !== 'rounded') return;
  const job = begin('正在复核并导出');
  if (!job) return;
  send(job, {
    source: JSON.stringify(shown.record.request), answer: JSON.stringify(shown.record.outcome), section: 'cells',
  }, ({ csv }) => {
    download(csv, 'text/csv', 'rollupround-reissued-cells.csv');
    notice('明细 CSV 已导出');
  });
};

controls();
void loadExample();
