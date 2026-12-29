#!/usr/bin/env bash
# lib/cepro.sh: Cepro, a little helper who lives on your desktop.
# Say "e hello cepro" to meet him, "e bye cepro" to send him home.

_cepro_app() { echo "${_E_LIB_DIR}/cepro/cepro.py"; }

_cepro_win() { declare -f _e_on_windows &>/dev/null && _e_on_windows; }

_cepro_home() {
  if _cepro_win && [[ -n "${APPDATA:-}" ]]; then
    local a="$APPDATA"; command -v cygpath &>/dev/null && a=$(cygpath -u "$a")
    echo "$a/e-ultra/cepro"
  else
    echo "${XDG_DATA_HOME:-$HOME/.local/share}/e-ultra/cepro"
  fi
}

# the python that can show him: GTK on Linux, tkinter on Windows
_cepro_py() {
  local p need
  if _cepro_win; then need="import tkinter"
  else need="import gi, cairo; gi.require_version('Gtk', '3.0'); gi.require_version('Gdk', '3.0')"; fi
  for p in ${E_CEPRO_PY:-} python3 /usr/bin/python3 python py; do
    command -v "$p" &>/dev/null || continue
    "$p" -c "$need" &>/dev/null && { command -v "$p"; return 0; }
  done
  return 1
}

_cepro_needs() {
  if _cepro_win; then echo "winget install -e --id Python.Python.3.12"; return; fi
  local s=""; [[ $EUID -ne 0 ]] && s="sudo "
  # a system that can't change while it runs: added its own way, there after a restart
  case "${E_PKG_ATOMIC:-}" in
    rpm-ostree) echo "${s}rpm-ostree install --idempotent --allow-inactive python3-gobject python3-cairo gtk3 gtk-layer-shell espeak-ng"; return ;;
    transactional-update) echo "${s}transactional-update --continue -n pkg install python3-gobject python3-gobject-cairo typelib-1_0-Gtk-3_0 typelib-1_0-GtkLayerShell-0_1 espeak-ng"; return ;;
    readonly) echo ""; return ;;
  esac
  case "${E_PKG_MGR:-}" in
    pacman) echo "${s}pacman -S --needed python-gobject python-cairo gtk3 gtk-layer-shell espeak-ng" ;;
    apt)    echo "${s}apt-get install -y python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-gtklayershell-0.1 espeak-ng" ;;
    dnf)    echo "${s}dnf install -y python3-gobject python3-cairo gtk3 gtk-layer-shell espeak-ng" ;;
    zypper) echo "${s}zypper install -y python3-gobject python3-gobject-cairo typelib-1_0-Gtk-3_0 typelib-1_0-GtkLayerShell-0_1 espeak-ng" ;;
    *)      echo "" ;;
  esac
}

# on Wayland desktops other than GNOME he lives on the desktop layer, which needs gtk-layer-shell
_cepro_layer_missing() {
  _cepro_win && return 1
  [[ -n "${WAYLAND_DISPLAY:-}" ]] || return 1
  [[ "${XDG_CURRENT_DESKTOP:-}" == *GNOME* ]] && return 1
  ! "$1" -c "import gi; gi.require_version('GtkLayerShell', '0.1'); from gi.repository import GtkLayerShell" &>/dev/null
}

_cepro_stop() {
  _cepro_running || return 0
  local pid; pid=$(<"$(_cepro_home)/pid")
  if _cepro_win; then taskkill //PID "$pid" //F &>/dev/null || true
  else kill "$pid" 2>/dev/null || true; sleep 0.3; fi
}

_cepro_ebin() {
  local f="${_E_SELF:-$SELF}"
  command -v realpath &>/dev/null && f=$(realpath "$f" 2>/dev/null || echo "$f")
  echo "$f"
}

_cepro_running() {
  local pf; pf="$(_cepro_home)/pid"
  [[ -f "$pf" ]] || return 1
  local pid; pid=$(<"$pf")
  [[ "$pid" =~ ^[0-9]+$ ]] || return 1
  if _cepro_win; then
    tasklist //FI "PID eq $pid" //NH 2>/dev/null | grep -qi python
  else
    kill -0 "$pid" 2>/dev/null && grep -qa cepro "/proc/$pid/cmdline" 2>/dev/null
  fi
}

_cepro_line() {   # the command that starts him, for autostart files
  local py="$1" app ebin; app=$(_cepro_app); ebin=$(_cepro_ebin)
  if _cepro_win && command -v cygpath &>/dev/null; then
    local pyw="${py%python.exe}pythonw.exe"; [[ -x "$pyw" ]] && py="$pyw"
    printf '"%s" "%s" --e "%s" --bash "%s"' "$(cygpath -w "$py")" "$(cygpath -w "$app")" \
      "$(cygpath -w "$ebin")" "$(cygpath -w "$(command -v bash)")"
  else
    printf '"%s" "%s" --e "%s"' "$py" "$app" "$ebin"
  fi
}

_cepro_start() {
  local py="$1" app ebin; app=$(_cepro_app); ebin=$(_cepro_ebin)
  _cepro_running && return 0
  if _cepro_win; then
    local pyw="${py%python.exe}pythonw.exe"; [[ -x "$pyw" ]] && py="$pyw"
    ( "$py" "$app" --e "$ebin" --bash "$(command -v bash)" >/dev/null 2>&1 </dev/null 3>&- & disown ) 2>/dev/null
  elif command -v setsid &>/dev/null; then
    setsid -f "$py" "$app" --e "$ebin" >/dev/null 2>&1 </dev/null 3>&-
  else
    ( nohup "$py" "$app" --e "$ebin" >/dev/null 2>&1 </dev/null 3>&- & disown ) 2>/dev/null
  fi
}

_cepro_conf_files() {
  local c="${XDG_CONFIG_HOME:-$HOME/.config}"
  [[ -f "$c/hypr/hyprland.conf" ]] && echo "$c/hypr/hyprland.conf"
  [[ -f "$c/sway/config" ]] && echo "$c/sway/config"
  return 0
}

_cepro_startup_dir() {
  local a="$APPDATA"; command -v cygpath &>/dev/null && a=$(cygpath -u "$a")
  echo "$a/Microsoft/Windows/Start Menu/Programs/Startup"
}

_cepro_autostart_add() {
  local py="$1" cmd f; cmd=$(_cepro_line "$py")
  if _cepro_win; then
    [[ -n "${APPDATA:-}" ]] || return 0
    mkdir -p "$(_cepro_startup_dir)"
    printf '@start "" %s\r\n' "$cmd" > "$(_cepro_startup_dir)/e-ultra-cepro.cmd"
    return 0
  fi
  local d="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
  mkdir -p "$d"
  printf '[Desktop Entry]\nType=Application\nName=Cepro\nComment=e ultra helper\nExec=%s\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\n' \
    "$cmd" > "$d/e-ultra-cepro.desktop"
  _cepro_autostart_remove_wm
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    if [[ "$f" == */hypr/* ]]; then printf '\n# e-ultra-cepro\nexec-once = %s\n' "$cmd" >> "$f"
    else printf '\n# e-ultra-cepro\nexec %s\n' "$cmd" >> "$f"; fi
  done < <(_cepro_conf_files)
}

_cepro_autostart_remove_wm() {
  local f tmp
  while IFS= read -r f; do
    [[ -n "$f" ]] && grep -q '^# e-ultra-cepro$' "$f" || continue
    tmp="$f.e-ultra.tmp"
    awk '/^# e-ultra-cepro$/ { skip=1; if (held && prev == "") held=0; next }
         skip { skip=0; next }
         { if (held) print prev; prev=$0; held=1 }
         END { if (held) print prev }' "$f" > "$tmp" && cat "$tmp" > "$f"
    rm -f "$tmp"
  done < <(_cepro_conf_files)
}

_cepro_autostart_remove() {
  if _cepro_win; then
    [[ -n "${APPDATA:-}" ]] && rm -f "$(_cepro_startup_dir)/e-ultra-cepro.cmd"
  else
    rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/autostart/e-ultra-cepro.desktop"
    _cepro_autostart_remove_wm
  fi
}

_cepro_say() { printf '  \033[38;5;141m✦ Cepro:\033[0m %s\n' "$*"; }

_cepro_hello() {
  local home py; home=$(_cepro_home)
  if ! _cepro_win && [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    _cepro_say "I need a desktop to live on. Try this from a terminal on your desktop."
    return 1
  fi
  if [[ -f "$home/installed" ]]; then
    py=$(_cepro_py) || { _cepro_say "My Python went missing. Run: $(_cepro_needs)"; return 1; }
    if _cepro_layer_missing "$py" && [[ -n "$(_cepro_needs)" ]]; then
      echo "  To live on your desktop instead of in a window, I need gtk-layer-shell:"
      echo -e "   ${CG}→${C0} ${CB}$(_cepro_needs)${C0}"
      printf "   ${CY}%s${C0} %s " "Install it?" "[y/N]"
      local a; _tty_read a "n"
      if _is_yes "$a"; then eval "$(_cepro_needs)" || _cepro_say "That didn't work, so I'll stay in a window for now."; fi
    fi
    local was=false; _cepro_running && was=true
    _cepro_stop
    _cepro_start "$py"
    if $was; then _cepro_say "Restarted. Fresh and up to date!"; else _cepro_say "I'm back!"; fi
    return 0
  fi
  echo
  printf '  \033[38;5;141m✦ You found me.\033[0m\n\n'
  echo "  I'm Cepro. I live on your desktop, play basketball, and teleport around."
  echo "  Click me and tell me what to do in plain English. I'll run it with e."
  echo "  Drag me off the screen to send me away until you log in again."
  echo "  I start when you log in. To remove me: e bye cepro"
  echo
  if ! py=$(_cepro_py); then
    local need; need=$(_cepro_needs)
    if [[ -z "$need" ]]; then
      echo "  I need Python 3 with GTK 3 (PyGObject and pycairo). Install those, then say hello again."
      return 1
    fi
    echo "  First I need a few things:"
    echo -e "   ${CG}→${C0} ${CB}${need}${C0}"
    printf "   ${CY}%s${C0} %s " "Install them and let me in?" "[y/N]"
    local a; _tty_read a "n"
    _is_yes "$a" || { echo "   $(_t 'Cancelled. Nothing was changed.')"; return 0; }
    eval "$need" || { _cepro_say "That didn't work, so I'll wait. Try again later."; return 1; }
    py=$(_cepro_py) || { _cepro_say "I still can't start. Is Python 3 with GTK 3 installed?"; return 1; }
  else
    printf "   ${CY}%s${C0} %s " "Let me in?" "[y/N]"
    local a; _tty_read a "n"
    _is_yes "$a" || { echo "   $(_t 'Cancelled. Nothing was changed.')"; return 0; }
  fi
  mkdir -p "$home"
  date -Iseconds > "$home/installed" 2>/dev/null || touch "$home/installed"
  _cepro_autostart_add "$py"
  _cepro_start "$py"
  echo
  _cepro_say "Thanks! Look at the corner of your screen."
}

_cepro_bye() {
  local home; home=$(_cepro_home)
  printf "   ${CY}%s${C0} %s " "Remove Cepro? He won't start when you log in anymore." "[y/N]"
  local a; _tty_read a "n"
  _is_yes "$a" || { echo "   $(_t 'Cancelled. Nothing was changed.')"; return 0; }
  _cepro_stop
  _cepro_autostart_remove
  rm -rf "$home"
  _cepro_say "Bye! Say e hello cepro if you ever want me back."
}

# returns 0 (and exits e) when the words were for Cepro
_cepro_match() {
  case "$I" in
    "hello cepro"|"hi cepro"|"hey cepro"|"hello, cepro"|"hi, cepro"|"hey, cepro") $DRY_RUN && return 1; _cepro_hello; exit $? ;;
    "bye cepro"|"goodbye cepro"|"bye, cepro"|"goodbye, cepro")
      $DRY_RUN && return 1
      [[ -f "$(_cepro_home)/installed" ]] || _cepro_running || return 1
      _cepro_bye; exit $? ;;
  esac
  return 1
}

# his colors, once he's moved in
if [[ -f "$(_cepro_home)/installed" ]]; then
  CG='\033[38;5;141m'
  # shellcheck disable=SC2034
  CL='\033[38;5;147m'
fi
