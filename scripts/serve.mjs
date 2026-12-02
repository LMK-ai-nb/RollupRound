import { createServer } from 'node:http';
import { readFile, readdir } from 'node:fs/promises';

const root = new URL('../dist/', import.meta.url);
const port = Number(process.env.ROLLUPROUND_PORT ?? 4186);
if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error('Invalid ROLLUPROUND_PORT.');
const exampleFiles = [];
for (const directory of ['examples/', 'examples/reissue/']) {
  for (const name of await readdir(new URL(directory, root))) {
    if (/^[a-z-]+\.json$/.test(name)) exampleFiles.push(directory + name);
  }
}
const paths = new Map([
  ['/', 'index.html'],
  ['/app.js', 'app.js'],
  ['/ui.js', 'ui.js'],
  ['/reissue.html', 'reissue.html'],
  ['/reissue-app.js', 'reissue-app.js'],
  ['/style.css', 'style.css'],
  ['/engine.js', 'engine.js'],
  ['/worker.js', 'worker.js'],
  ...exampleFiles.map(name => ['/' + name, name]),
]);
const types = { html: 'text/html', css: 'text/css', js: 'text/javascript', json: 'application/json' };

const server = createServer(async (request, response) => {
  const pathname = request.url?.split('?', 1)[0];
  const filename = paths.get(pathname);
  if (!filename || !['GET', 'HEAD'].includes(request.method)) {
    response.writeHead(404).end();
    return;
  }
  try {
    const bytes = await readFile(new URL(filename, root));
    const ext = filename.slice(filename.lastIndexOf('.') + 1);
    response.writeHead(200, {
      'Content-Type': `${types[ext]}; charset=UTF-8`,
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    response.end(request.method === 'GET' ? bytes : undefined);
  } catch (error) {
    console.error(error.message);
    response.writeHead(500).end('Build the local workbench first.');
  }
});
server.listen(port, '127.0.0.1', () => console.log(`http://127.0.0.1:${server.address().port}`));
