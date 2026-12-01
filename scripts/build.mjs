import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const moon = spawnSync('moon', ['build', 'bridge', '--target', 'js', '--release', '--deny-warn'], {
  cwd: root,
  stdio: 'inherit',
});
if (moon.error) throw moon.error;
if (moon.status !== 0) process.exit(moon.status ?? 2);
mkdirSync(new URL('../dist/', import.meta.url), { recursive: true });
copyFileSync(
  new URL('../_build/js/release/build/bridge/bridge.js', import.meta.url),
  new URL('../dist/engine.js', import.meta.url),
);
