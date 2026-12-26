#!/usr/bin/env bash
set -euo pipefail

dest="$HOME/.gemini/config/agents"
plugin_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
agents=(repo-explorer.md evidence-collector.md log-summarizer.md)
removed=false

for name in "${agents[@]}"; do
  target="$dest/$name"
  if [[ -f "$target" ]]; then
    source="$plugin_root/antigravity-agents/$name"
    if ! cmp -s "$source" "$target"; then
      echo "Refusing to remove modified or independently installed agent: $target" >&2
      exit 73
    fi
  fi
done

for name in "${agents[@]}"; do
  target="$dest/$name"
  if [[ -f "$target" ]]; then
    rm -f "$target"
    echo "  removed $target"
    removed=true
  fi
done

if [[ "$removed" == false ]]; then
  echo "  no cheap-dev-workers Antigravity personal agents found in $dest"
fi
