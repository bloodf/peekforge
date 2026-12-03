#!/bin/bash
# Builds the offline markdown renderer into Resources/Web (committed, so Xcode builds need no JS toolchain).
set -euo pipefail
cd "$(dirname "$0")"
bun install --frozen-lockfile 2>/dev/null || bun install
OUT=../Resources/Web
rm -rf "$OUT" && mkdir -p "$OUT/katex"
bun build src/main.js --outfile "$OUT/app.js" --format iife --target browser --minify --define import.meta.url=document.baseURI
cp node_modules/mermaid/dist/mermaid.min.js "$OUT/"
cp node_modules/katex/dist/katex.min.css "$OUT/katex/"
cp -R node_modules/katex/dist/fonts "$OUT/katex/"
cp node_modules/highlight.js/styles/github.min.css "$OUT/hljs-light.css"
cp node_modules/highlight.js/styles/github-dark.min.css "$OUT/hljs-dark.css"
cp node_modules/markdown-it-github-alerts/styles/github-colors-light.css "$OUT/alerts-light.css"
cp node_modules/markdown-it-github-alerts/styles/github-colors-dark-media.css "$OUT/alerts-dark.css"
cp node_modules/markdown-it-github-alerts/styles/github-base.css "$OUT/alerts-base.css"
cp index.html style.css "$OUT/"
echo "built $(du -sh "$OUT" | cut -f1) into $OUT"
