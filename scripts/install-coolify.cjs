const { spawnSync } = require('node:child_process');
const { readFileSync, writeFileSync } = require('node:fs');

const registry = process.env.NPM_CONFIG_REGISTRY || '';
if (!/^https:\/\/npm\.devneeds\.ir\/t\/[\w-]+\/?$/.test(registry)) {
  console.error('Set NPM_CONFIG_REGISTRY to the DevNeeds npm mirror URL in Coolify build variables.');
  process.exit(1);
}

const lockfile = 'package-lock.json';
const original = readFileSync(lockfile, 'utf8');
const lock = JSON.parse(original);
const mirror = `${registry.replace(/\/$/, '')}/`;
const publicRegistry = 'https://registry.npmjs.org/';

// npm's automatic host replacement drops the mirror's token path.
for (const entry of Object.values(lock.packages)) {
  if (entry.resolved?.startsWith(publicRegistry)) {
    entry.resolved = mirror + entry.resolved.slice(publicRegistry.length);
  }
}

try {
  writeFileSync(lockfile, JSON.stringify(lock, null, 2));
  console.log('Installing npm dependencies via npm.devneeds.ir');
  const result = spawnSync('npm', ['ci', '--no-audit', '--replace-registry-host=never', '--loglevel=silent'], {
    stdio: 'inherit',
  });
  process.exitCode = result.status ?? 1;
  if (process.exitCode !== 0) {
    console.error('npm ci failed. Check the DevNeeds registry URL and its reachability from the build environment.');
  }
} finally {
  writeFileSync(lockfile, original);
}
