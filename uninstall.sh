#!/bin/sh
# e ultra uninstaller
# Usage:
#   sudo ./uninstall.sh
#   ./uninstall.sh --user
#   ./uninstall.sh --prefix DIR
set -e

if [ "${1:-}" = "--user" ]; then
  PREFIX="${HOME}/.local"
elif [ "${1:-}" = "--prefix" ] && [ -n "${2:-}" ]; then
  PREFIX="$2"
elif [ "$(id -u)" -eq 0 ]; then
  PREFIX="/usr/local"
else
  PREFIX="${HOME}/.local"
fi

DEST="${PREFIX}/share/e-ultra"
BIN="${PREFIX}/bin/e"

echo "Removing e ultra from ${PREFIX} ..."

if [ -f "$BIN" ]; then
  if grep -q "e-ultra" "$BIN" 2>/dev/null; then
    rm -f "$BIN"
    echo "  Removed: ${BIN}"
  else
    echo "  Skipped: ${BIN} (not an e ultra wrapper)"
  fi
fi

if [ -d "$DEST" ]; then
  rm -rf "$DEST"
  echo "  Removed: ${DEST}"
fi

for rc in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
  if [ -f "$rc" ] && grep -q "# added by e ultra" "$rc" 2>/dev/null; then
    sed -i '/# added by e ultra$/d' "$rc"
    echo "  Cleaned:  ${rc}"
  fi
done

CACHE="${XDG_CACHE_HOME:-${HOME}/.cache}/e-ultra"
if [ -d "$CACHE" ]; then
  printf "  Remove cache %s? [y/N] " "$CACHE"
  read -r R || R=n; R="${R:-n}"
  case "$R" in y|Y) rm -rf "$CACHE"; echo "  Removed: ${CACHE}" ;; esac
fi

echo "  Done."
