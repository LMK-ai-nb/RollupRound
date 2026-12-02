import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const moon = spawnSync('moon', ['build', 'bridge', '--target', 'js', '--release', '--deny-warn'], {
  cwd: root,
  stdio: 'inherit',
});
if (moon.error) throw moon.error;
if (moon.status !== 0) process.exit(moon.status ?? 2);

const distribution = new URL('../dist/', import.meta.url);
mkdirSync(new URL('examples/reissue/', distribution), { recursive: true });
copyFileSync(
  new URL('../_build/js/release/build/bridge/bridge.js', import.meta.url),
  new URL('engine.js', distribution),
);
for (const name of ['index.html', 'style.css', 'app.js', 'ui.js', 'worker.js', 'reissue.html', 'reissue-app.js']) {
  copyFileSync(new URL(`../web/${name}`, import.meta.url), new URL(name, distribution));
}
for (const directory of ['examples/', 'examples/reissue/']) {
  const files = readdirSync(new URL('../' + directory, import.meta.url));
  for (const name of files) {
    if (/^[a-z-]+\.json$/.test(name)) {
      copyFileSync(new URL('../' + directory + name, import.meta.url), new URL(directory + name, distribution));
    }
  }
}
