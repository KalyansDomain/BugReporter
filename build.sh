#!/bin/bash
# Builds index.html (standalone, browser-only storage) from src/bugreporter.html (the Claude artifact source).
set -euo pipefail
cd "$(dirname "$0")"
{
  printf '%s\n' '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><style>:root{color-scheme:light;padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)}body{margin:0;font:14px system-ui,sans-serif}img{max-width:100%}[hidden]{display:none!important}</style></head><body>'
  cat src/bugreporter.html
  printf '\n%s\n' '</body></html>'
} > index.html
echo "index.html built"
