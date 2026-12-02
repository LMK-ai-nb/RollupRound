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
mkdirSync(new URL('examples/', distribution), { recursive: true });
copyFileSync(
  new URL('../_build/js/release/build/bridge/bridge.js', import.meta.url),
  new URL('engine.js', distribution),
);
for (const name of ['index.html', 'style.css', 'app.js', 'worker.js']) {
  copyFileSync(new URL(`../web/${name}`, import.meta.url), new URL(name, distribution));
}
for (const name of readdirSync(new URL('../examples/', import.meta.url))) {
  if (/^[a-z-]+\.json$/.test(name)) {
    copyFileSync(
      new URL(`../examples/${name}`, import.meta.url),
      new URL(`examples/${name}`, distribution),
    );
  }
}
