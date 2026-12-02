const byId = id => document.getElementById(id);
const request = byId('request');
const selector = byId('example');
const result = byId('result');
const status = byId('status');
const allowedSamples = new Set(['regional-emissions', 'training-places', 'monthly-revision', 'locked-conflict']);
const maxFileBytes = 8_000_000;
let active = null;
let shown = null;
let inputVersion = 0;

function notice(message, error = false) {
  status.textContent = message;
  status.classList.toggle('error', error);
}

function controls() {
  const busy = active !== null;
  for (const id of ['request', 'example', 'load']) byId(id).disabled = busy;
  byId('cancel').disabled = !busy;
  byId('run').disabled = busy || !request.value.trim();
  byId('verify').disabled = busy || !request.value.trim();
  byId('export').disabled = shown === null;
  byId('csv').disabled = busy || shown?.report.status !== 'rounded';
  const note = byId('result-note');
  note.hidden = shown === null || shown.source === request.value;
  note.textContent = note.hidden ? '' : '当前输入已变更，下方保留上一份报告。';
}

function element(name, text) {
  const node = document.createElement(name);
  if (text !== undefined) node.textContent = text;
  return node;
}

function metricList(values) {
  const list = element('dl');
  list.className = 'metrics';
  for (const [label, value, id] of values) {
    const pair = element('div');
    const number = element('dd', String(value));
    if (id) number.id = id;
    pair.append(element('dt', label), number);
    list.append(pair);
  }
  return list;
}

function dataTable(headers, rows) {
  const scroll = element('div');
  scroll.className = 'scroll';
  const table = element('table');
  const head = element('thead');
  const heading = element('tr');
  for (const label of headers) {
    const th = element('th', label);
    th.scope = 'col';
    heading.append(th);
  }
  head.append(heading);
  const body = element('tbody');
  for (const row of rows) {
    const line = element('tr');
    for (const item of row) line.append(element('td', String(item)));
    body.append(line);
  }
  table.append(head, body);
  scroll.append(table);
  return scroll;
}

function axisTable(title, items) {
  const axis = element('div');
  const children = new Map();
  for (const node of items) {
    if (!children.has(node.parent)) children.set(node.parent, []);
    children.get(node.parent).push(node);
  }
  const rows = [];
  function append(parent, depth) {
    for (const node of children.get(parent) ?? []) {
      rows.push(['　'.repeat(depth) + node.id, node.raw, node.rounded]);
      append(node.id, depth + 1);
    }
  }
  append(null, 0);
  axis.append(element('h3', title), dataTable(['层级', '原始', '发布'], rows));
  return axis;
}

function showFailure(failures, container) {
  for (const attempt of failures) {
    const section = element('section');
    section.append(element('h3', '尝试总计 ' + attempt.total));
    section.append(metricList([
      ['需要的流量', attempt.required_units], ['最多可送', attempt.routed_units],
      ['缺口', attempt.deficit_units],
    ]));
    section.append(dataTable(['跨割起点', '跨割终点', '剩余容量'],
      attempt.cut.crossing.slice(0, 100).map(edge => [edge.from, edge.to, edge.capacity])));
    if (attempt.cut.crossing.length > 100) {
      section.append(element('p', '已显示前 100 条跨割边，完整证明见报告。'));
    }
    container.append(section);
  }
}

function render(report) {
  result.replaceChildren();
  if (report.status === 'infeasible') {
    showFailure(report.conflict.attempts, result);
    return;
  }
  const table = report.result;
  const metrics = [['发布总计', table.total, 'grand-total'], ['绝对误差和', table.absolute_error]];
  if (table.previous_cells) metrics.push(['改动格数', table.changed_cells + ' / ' + table.previous_cells]);
  result.append(metricList(metrics));
  const axes = element('section');
  axes.className = 'axes';
  axes.append(axisTable('行小计', table.rows), axisTable('列小计', table.columns));
  result.append(axes);
  const cells = element('section');
  cells.append(element('h3', '发布明细'));
  const shownCells = table.cells.slice(0, 120);
  cells.append(dataTable(['行', '列', '原始', '发布', '上版'], shownCells.map(cell =>
    [cell.row, cell.column, cell.raw, cell.rounded, cell.previous ?? '—'])));
  if (shownCells.length < table.cells.length) {
    cells.append(element('p', '已显示前 120 格，完整表格可导出。'));
  }
  result.append(cells);
  if (table.preferred_failure) showFailure([table.preferred_failure], result);
}

function finish(job) {
  if (active !== job) return false;
  active = null;
  job.worker.terminate();
  controls();
  return true;
}

function execute(source, answer, section) {
  if (active) return;
  inputVersion += 1;
  let job;
  try {
    job = { worker: new Worker('./worker.js', { type: 'module' }) };
    active = job;
    controls();
    notice(section ? '正在复核并导出' : answer === undefined ? '正在求解并复核' : '正在复核报告');
    job.worker.onmessage = ({ data }) => {
      if (!finish(job)) return;
      if (data.error) {
        const prefix = data.error.path ? data.error.path + ' · ' : '';
        notice(prefix + data.error.message, true);
        return;
      }
      if (data.csv !== undefined) {
        download(data.csv, 'text/csv', 'rollupround-cells.csv');
        notice('明细 CSV 已导出');
        return;
      }
      shown = { source, report: data.report };
      render(data.report);
      notice(data.report.status === 'infeasible' ? '无可行表，缺口证明已复核' : '发布表已就绪，证明已复核');
      controls();
    };
    job.worker.onerror = event => {
      event.preventDefault();
      if (finish(job)) notice('计算线程启动失败，请重试。', true);
    };
    job.worker.postMessage({ source, answer, section });
  } catch (error) {
    if (job) finish(job);
    notice(error.message, true);
  }
}

async function loadModel(load, name) {
  const version = ++inputVersion;
  try {
    const source = await load();
    if (version !== inputVersion || active) return;
    request.value = source;
    selector.value = name;
    notice('请求已载入');
    controls();
  } catch (error) {
    if (version === inputVersion) notice(error.message, true);
  }
}

function sample(name) {
  if (!allowedSamples.has(name)) return;
  void loadModel(async () => {
    const response = await fetch('./examples/' + name + '.json');
    if (!response.ok) throw new Error('样例载入失败。');
    return response.text();
  }, name);
}

async function readLocal(file) {
  if (file.size > maxFileBytes) throw new Error('请选择 8 MB 以内的 JSON 文件。');
  const buffer = await file.arrayBuffer();
  return new TextDecoder('utf-8', { fatal: true }).decode(buffer);
}

request.addEventListener('input', () => {
  inputVersion += 1;
  selector.value = 'custom';
  notice('请求已编辑');
  controls();
});
selector.onchange = () => sample(selector.value);
byId('run').onclick = () => execute(request.value);
byId('cancel').onclick = () => {
  if (active && finish(active)) notice('已停止本次运行');
};
byId('load').onclick = () => byId('request-file').click();
byId('request-file').onchange = event => {
  const file = event.target.files[0];
  event.target.value = '';
  if (file) void loadModel(() => readLocal(file), 'custom');
};
byId('verify').onclick = () => byId('answer-file').click();
byId('answer-file').onchange = async event => {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file) return;
  const version = ++inputVersion;
  const source = request.value;
  try {
    const answer = await readLocal(file);
    if (version === inputVersion) execute(source, answer);
  } catch (error) {
    if (version === inputVersion) notice(error.message, true);
  }
};
function download(body, type, name) {
  const url = URL.createObjectURL(new Blob([body], { type }));
  const link = element('a');
  link.href = url;
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
byId('export').onclick = () => {
  if (shown) download(JSON.stringify(shown.report, null, 2) + '\n', 'application/json', 'rollupround-report.json');
};
byId('csv').onclick = () => {
  if (shown?.report.status === 'rounded') execute(shown.source, JSON.stringify(shown.report), 'cells');
};

controls();
sample(selector.value);
