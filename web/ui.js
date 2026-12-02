const maxFileBytes = 8_000_000;

export function element(name, text) {
  const node = document.createElement(name);
  if (text !== undefined) node.textContent = text;
  return node;
}

export function metricList(values) {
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

export function dataTable(headers, rows) {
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

export function showFailure(failures, container) {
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

export async function readLocal(file) {
  if (file.size > maxFileBytes) throw new Error('请选择 8 MB 以内的 JSON 文件。');
  const buffer = await file.arrayBuffer();
  return new TextDecoder('utf-8', { fatal: true }).decode(buffer);
}

export function download(body, type, name) {
  const url = URL.createObjectURL(new Blob([body], { type }));
  const link = element('a');
  link.href = url;
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
