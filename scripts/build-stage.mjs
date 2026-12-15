#!/usr/bin/env node
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { existsSync, statSync } from 'node:fs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..');
const entry = path.join(repoRoot, 'agy-plugin/sidecars/switcher/stage-src/ring-stage.mjs');
const outFile = path.join(repoRoot, 'agy-plugin/sidecars/switcher/public/ring-stage.js');

const extraModuleDirs = [
  process.env.QUOTADECK_NODE_MODULES,
  path.join(repoRoot, 'node_modules'),
].filter((p) => p && existsSync(p));

const req = createRequire(import.meta.url);

async function loadRolldown() {
  for (const dir of extraModuleDirs) {
    const candidate = path.join(dir, 'rolldown/dist/index.mjs');
    if (existsSync(candidate)) {
      return import(candidate);
    }
  }
  return req('rolldown');
}

async function main() {
  const rolldown = await loadRolldown();
  const bundle = await rolldown.rolldown({
    input: entry,
    resolve: {
      modules: [...extraModuleDirs, 'node_modules'],
    },
  });

  await bundle.write({
    file: outFile,
    format: 'iife',
    name: 'QuotaRingStageBundle',
    minify: true,
    comments: { legal: false },
  });
  await bundle.close();

  const sizeKb = (statSync(outFile).size / 1024).toFixed(1);
  console.log(`Built ${outFile} (${sizeKb} KB)`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
