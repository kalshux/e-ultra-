#!/bin/sh
# e ultra installer
# Usage:
#   sudo ./install.sh          system-wide, /usr/local
#   ./install.sh --user        ~/.local
#   ./install.sh --prefix DIR
set -e
umask 022

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
# the version is written in one place: the VERSION="..." line at the top of e
E_VERSION=$(sed -n 's/^VERSION="\([^"]*\)".*/\1/p' "${REPO_DIR}/e" 2>/dev/null | head -n 1)

if [ "${1:-}" = "--user" ]; then
  PREFIX="${HOME}/.local"
elif [ "${1:-}" = "--prefix" ] && [ -n "${2:-}" ]; then
  PREFIX="$2"
elif [ "$(id -u)" -eq 0 ]; then
  PREFIX="/usr/local"
else
  echo "Not root. Installing to ~/.local  (add --user to suppress this message)"
  PREFIX="${HOME}/.local"
fi

DEST="${PREFIX}/share/e-ultra"
BIN="${PREFIX}/bin/e"

if ! command -v bash >/dev/null 2>&1; then
  echo "e ultra needs bash. Install it first:" >&2
  if command -v apk >/dev/null 2>&1; then echo "  apk add bash" >&2
  elif command -v pkg >/dev/null 2>&1; then echo "  pkg install bash" >&2
  else echo "  (use your package manager to install bash)" >&2; fi
  exit 1
fi

if command -v e >/dev/null 2>&1; then
  existing=$(command -v e)
  if [ "$existing" != "$BIN" ]; then
    printf "WARNING: existing 'e' found at %s\nOverwrite? [y/N] " "$existing"
    read -r REPLY; REPLY="${REPLY:-n}"
    case "$REPLY" in y|Y) ;; *) echo "Aborted."; exit 0 ;; esac
  fi
fi

echo "Installing e ultra v${E_VERSION} → ${DEST}"
mkdir -p "${DEST}/lib" "${PREFIX}/bin"

cp -r "${REPO_DIR}/lib/."      "${DEST}/lib/"
cp    "${REPO_DIR}/e"          "${DEST}/e"
cp    "${REPO_DIR}/hooks.example.sh" "${DEST}/" 2>/dev/null || true

chmod 755 "${DEST}" "${DEST}/lib" "${DEST}/e" "${DEST}"/lib/*.sh

cat > "$BIN" << EOF
#!/bin/sh
exec bash "${DEST}/e" "\$@"
EOF
chmod 755 "$BIN"

echo "  Wrapper:  ${BIN}"
echo "  Source:   ${DEST}/e"

if [ "$PREFIX" = "${HOME}/.local" ]; then
  case ":${PATH}:" in
    *":${HOME}/.local/bin:"*) ;;
    *)
      added=""
      # Git Bash on Windows starts with no ~/.bashrc
      case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) [ -f "${HOME}/.bashrc" ] || : > "${HOME}/.bashrc" ;; esac
      for rc in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
        [ -f "$rc" ] || continue
        grep -q "# added by e ultra" "$rc" 2>/dev/null && continue
        printf '\nexport PATH="$HOME/.local/bin:$PATH"  # added by e ultra\n' >> "$rc"
        added="${added} ${rc}"
      done
      if [ -n "$added" ]; then
        echo "  PATH:     added ~/.local/bin to${added}"
        echo "            open a new terminal before running e"
      else
        echo "  NOTE: Add ~/.local/bin to PATH:  export PATH=\"\$HOME/.local/bin:\$PATH\""
      fi
      ;;
  esac
fi

echo "  Done.  Try: e --version"
