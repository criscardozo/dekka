#!/bin/bash
# Checks that the web clients parse as ES5: the iPad runs Safari 9 (iOS 9.3.5),
# where a single `let`, arrow function or template literal blanks the page.
# Covers apps/web/*.js and the inline <script> blocks of apps/web/*.html.
#
#   scripts/check-es5.sh
#
# Needs Node. acorn is installed once into a cache directory, not the repo.
set -euo pipefail
cd "$(dirname "$0")/.."

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/dekka-es5check"
if [[ ! -d "$CACHE/node_modules/acorn" ]]; then
  mkdir -p "$CACHE"
  npm install --silent --prefix "$CACHE" acorn@8 >/dev/null
fi

NODE_PATH="$CACHE/node_modules" node - apps/web/*.js apps/web/*.html <<'JS'
const acorn = require('acorn');
const fs = require('fs');
let failed = 0;
for (const file of process.argv.slice(2)) {
  const text = fs.readFileSync(file, 'utf8');
  const sources = [];
  if (file.endsWith('.html')) {
    const re = /<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/g;
    let m;
    while ((m = re.exec(text))) {
      const line = text.slice(0, m.index).split('\n').length;
      sources.push({ code: m[1], offset: line - 1 });
    }
  } else {
    sources.push({ code: text, offset: 0 });
  }
  for (const { code, offset } of sources) {
    try {
      acorn.parse(code, { ecmaVersion: 5 });
    } catch (e) {
      failed++;
      const line = e.loc ? e.loc.line + offset : '?';
      console.error(`✗ ${file}:${line}: ${e.message.replace(/ \(\d+:\d+\)$/, '')}`);
    }
  }
  if (!failed) console.log(`✓ ${file}`);
}
process.exit(failed ? 1 : 0);
JS
