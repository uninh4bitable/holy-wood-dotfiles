#!/usr/bin/env bash
# Compile every shell/**/*.frag to the .qsb next to it (what the shell loads), with the same
# targets as upstream. Requires qt6-shadertools. tools/validate.sh checks they are current.
set -euo pipefail
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
QSB=/usr/lib/qt6/bin/qsb
[[ -x "$QSB" ]] || { echo "qsb not found: sudo pacman -S qt6-shadertools" >&2; exit 1; }
n=0
while IFS= read -r -d '' f; do
  "$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f"
  n=$((n + 1))
done < <(find "$REPO/shell" -name '*.frag' -print0)
echo "compiled $n shader(s); restart the shell to load them: systemctl --user restart mugen-shell"
