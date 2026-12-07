#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts" "$tmp/tests" "$tmp/shims"
cp "$root/scripts/test-offline.sh" "$tmp/scripts/"
cp "$root/tests/test-panel.sh" "$tmp/tests/"
ln -s "$root/orca" "$tmp/orca"
ln -s "$root/bin" "$tmp/bin"

export SHIM_HOME="$HOME" REAL_NODE="${PANEL_NODE:-$(node -p process.execPath)}"
cat > "$tmp/shims/node" <<'SH'
#!/bin/sh
[ "$HOME" = "$SHIM_HOME" ] || exit 1
exec "$REAL_NODE" "$@"
SH
chmod +x "$tmp/shims/node"
unset PANEL_NODE
export PATH="$tmp/shims:$PATH"
bash "$tmp/scripts/test-offline.sh" > "$tmp/log"
grep -F "ok   every field and every unreadable file agrees" "$tmp/log" || {
  cat "$tmp/log" >&2
  exit 1
}

if PANEL_NODE=/usr/bin/false bash "$tmp/tests/test-panel.sh" > "$tmp/log" 2>&1; then
  echo "FAIL panel drift suite passed with unusable Node" >&2
  exit 1
fi
grep -F 'Node with TypeScript support' "$tmp/log"
