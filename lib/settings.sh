#!/usr/bin/env bash
# e-ultra/lib/settings.sh: the `e ultra` settings menu and the config file behind it
# Requires: helper_box, ask_input, color vars from parent e script

E_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/e-ultra/config"

E_SETTING_KEYS=(lang no_password confirm_install confirm_delete confirm_close confirm_services confirm_power confirm_files confirm_git confirm_config simplify explain trash ai_help ai_model)

declare -A E_SET=(
  [lang]=auto
  [no_password]=no
  [confirm_install]=yes
  [confirm_delete]=yes
  [confirm_close]=yes
  [confirm_services]=yes
  [confirm_power]=yes
  [confirm_files]=no
  [confirm_git]=yes
  [confirm_config]=yes
  [simplify]=0
  [explain]=yes
  [trash]=yes
  [ai_help]=ask
  [ai_model]=qwen2.5-coder
  [nix_installs]=config
)

declare -A E_SET_LABEL=(
  [lang]="Language"
  [no_password]="Run sudo commands without my password"
  [confirm_install]="Ask before install/remove"
  [confirm_delete]="Ask before deleting"
  [confirm_close]="Ask before closing apps"
  [confirm_services]="Ask before service changes"
  [confirm_power]="Ask before restart/shutdown"
  [confirm_files]="Ask before move/copy"
  [confirm_git]="Ask before git push"
  [confirm_config]="Ask before changing config files"
  [simplify]="Simplify level"
  [explain]="Explain each command"
  [trash]="Delete to trash if possible"
  [ai_help]="Ask an AI when e doesn't know"
  [ai_model]="Local AI model (Ollama)"
  [nix_installs]="NixOS: install apps with"
)

# settings that pick one of a few words instead of on/off (the first is the default)
declare -A E_SET_CHOICES=(
  [ai_help]="ask yes no"
  [nix_installs]="config profile"
)
declare -A E_SET_CHOICE_NAME=(
  [ai_help:ask]="ask first"
  [ai_help:yes]="on"
  [ai_help:no]="off"
  [nix_installs:config]="configuration.nix"
  [nix_installs:profile]="nix-env"
)

# settings that take a word you type, like a model name
declare -A E_SET_TEXT=([ai_model]=1)
_set_text_ok() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._:/-]*$ ]]; }

# only show the NixOS setting on NixOS
declare -f _e_is_nixos &>/dev/null && _e_is_nixos && E_SETTING_KEYS+=(nix_installs)

# ── no password for e's sudo commands ───────────────────────────────────────
# e never stores your password. Turning this on adds a sudo rule
# (/etc/sudoers.d/e-ultra) that lets you run the package manager, reboot and
# poweroff without typing it. Turning it off deletes the rule.
_np_file() { echo "${E_SUDOERS_FILE:-/etc/sudoers.d/e-ultra}"; }
# the programs the rule covers: whichever of these this system has
_np_cmds() {
  local c p
  for c in pacman apt-get apt dnf zypper xbps-install xbps-remove apk nixos-rebuild; do
    p=$(command -v "$c" 2>/dev/null) && [[ "$p" == /* ]] && echo "$p"
  done
  # with "" sudo allows them only with no arguments: reboot and poweroff are
  # links to systemctl, so without it the rule would cover all of systemctl
  for c in reboot poweroff; do
    p=$(command -v "$c" 2>/dev/null) && [[ "$p" == /* ]] && echo "$p \"\""
  done
}
_np_rule() {
  local u="$1" list
  list=$(_np_cmds | paste -sd, - | sed 's/,/, /g')
  [[ -n "$list" ]] || return 1
  echo "# Added by e ultra. It lets $u run these without a password."
  echo "# Turn it off with: e ultra set no_password off"
  echo "$u ALL=(root) NOPASSWD: $list"
}
_np_visudo() { command -v visudo 2>/dev/null || { [[ -x /usr/sbin/visudo ]] && echo /usr/sbin/visudo; }; }
# turn it on (asks first) or off; returns 1 when nothing changed
_np_set() {
  local want="$1" f u tmp v; f=$(_np_file)
  if [[ "$want" == no ]]; then
    sudo rm -f "$f" || return 1
    _t 'Done. sudo asks for your password again.'; echo; return 0
  fi
  if declare -f _e_on_windows &>/dev/null && _e_on_windows; then
    _t "Windows has no sudo, so there's nothing to turn on."; echo; return 1
  fi
  if (( EUID == 0 )); then _t "You're root, so e never needs a password."; echo; return 1; fi
  command -v sudo &>/dev/null || { _t 'This needs sudo, and it is not installed.'; echo; return 1; }
  v=$(_np_visudo) || { _t "Can't find visudo, which checks the rule before it's saved."; echo; return 1; }
  u=$(id -un)
  [[ "$u" =~ ^[a-z_][a-z0-9_.-]*$ ]] || { _t "Your username has characters sudo rules can't use safely."; echo; return 1; }
  tmp=$(mktemp) || return 1
  _np_rule "$u" > "$tmp" || { rm -f "$tmp"; _t 'No package manager found to allow.'; echo; return 1; }
  echo
  _t 'e never saves your password. Instead, this adds a sudo rule so these run without one:'; echo
  sed -n '3s/^.*NOPASSWD: //p' "$tmp" | tr ',' '\n' | sed 's/^ */    /'
  echo
  _t 'Anything running as you could then install packages as root, so only turn this on if you are the only one using this account.'; echo
  printf '  %s %s ' "$(_t 'Turn it on?')" "$(_t '[y/N]')"
  _tty_read REPLY "n"
  _is_yes "$REPLY" || { rm -f "$tmp"; echo "  $(_t 'Cancelled. Nothing was changed.')"; return 1; }
  if ! "$v" -cqf "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"; _t "sudo didn't accept the rule, so nothing was changed."; echo; return 1
  fi
  _t 'sudo asks for your password one last time:'; echo
  if ! sudo install -m 0440 "$tmp" "$f"; then rm -f "$tmp"; return 1; fi
  rm -f "$tmp"
  _t 'Done. e runs these without asking for your password. Turn it off with: e ultra set no_password off'; echo
}

SIMPLIFY_NAMES=("0 full" "1 simple" "2 simplest")

settings_load() {
  [[ -f "$E_CONFIG" ]] || return 0
  local line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*([a-z_]+)[[:space:]]*=[[:space:]]*([A-Za-z0-9._:/-]+)[[:space:]]*$ ]] || continue
    key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
    [[ -n "${E_SET[$key]+x}" ]] || continue
    if [[ "$key" == "simplify" ]]; then
      [[ "$val" =~ ^[0-2]$ ]] && E_SET[$key]="$val"
    elif [[ "$key" == "lang" ]]; then
      [[ "$val" == auto || " ${E_LANGS[*]:-en} " == *" $val "* ]] && E_SET[$key]="$val"
    elif [[ -n "${E_SET_CHOICES[$key]+x}" ]]; then
      [[ " ${E_SET_CHOICES[$key]} " == *" $val "* ]] && E_SET[$key]="$val"
    elif [[ -n "${E_SET_TEXT[$key]+x}" ]]; then
      _set_text_ok "$val" && E_SET[$key]="$val"
    else
      [[ "$val" =~ ^(yes|no)$ ]] && E_SET[$key]="$val"
    fi
  done < "$E_CONFIG"
}

settings_save() {
  mkdir -p "$(dirname "$E_CONFIG")"
  {
    echo "# e ultra settings. Edit here or run: e ultra"
    echo "# lang: auto, ${E_LANGS[*]:-en}"
    local k
    for k in "${E_SETTING_KEYS[@]}"; do echo "$k=${E_SET[$k]}"; done
  } > "$E_CONFIG"
}

_lang_name() {
  local i
  for i in "${!E_LANGS[@]}"; do [[ "${E_LANGS[$i]}" == "$1" ]] && { echo "${E_LANG_NAMES[$i]}"; return; }; done
  echo "$1"
}

settings_value() {
  local k="$1"
  if [[ "$k" == "simplify" ]]; then _t "${SIMPLIFY_NAMES[${E_SET[$k]}]}"
  elif [[ "$k" == "lang" ]]; then
    if [[ "${E_SET[$k]}" == auto ]]; then _t 'auto'; else _lang_name "${E_SET[$k]}"; fi
  elif [[ -n "${E_SET_CHOICES[$k]+x}" ]]; then _t "${E_SET_CHOICE_NAME[$k:${E_SET[$k]}]:-${E_SET[$k]}}"
  elif [[ -n "${E_SET_TEXT[$k]+x}" ]]; then printf '%s' "${E_SET[$k]}"
  elif [[ "${E_SET[$k]}" == yes ]]; then _t on
  else _t off
  fi
}

# width of the label column: the longest label in the current language
_set_col() {
  local k w=20 d
  for k in "${E_SETTING_KEYS[@]}"; do d=$(_dw "$(_t "${E_SET_LABEL[$k]}")"); (( d + 1 > w )) && w=$(( d + 1 )); done
  echo "$w"
}

settings_show() {
  local k col; col=$(_set_col)
  for k in "${E_SETTING_KEYS[@]}"; do
    echo "  $(_pad "$(_t "${E_SET_LABEL[$k]}")" "$col") $(settings_value "$k")"
  done
  echo -e "\n  ${CD}$(_t 'Saved in %s' "$E_CONFIG")${C0}"
}

settings_set() {
  local k="${1:-}" v="${2:-}"
  [[ "$k" == language ]] && k=lang
  [[ "$k" != lang && -z "${E_SET_CHOICES[$k]+x}" && -z "${E_SET_TEXT[$k]+x}" ]] && case "${v,,}" in on|true|1) [[ "$k" != simplify ]] && v=yes ;; off|false) v=no ;; esac
  if [[ -z "${E_SET[$k]+x}" ]]; then
    echo -e "  ${CR}e:${C0} $(_t 'unknown setting "%s". Settings: %s' "$k" "${E_SETTING_KEYS[*]}")"
    return 1
  fi
  if [[ "$k" == lang ]]; then
    v="${v,,}"
    if [[ "$v" != auto && " ${E_LANGS[*]:-en} " != *" $v "* ]]; then
      echo -e "  ${CR}e:${C0} $(_t 'language takes auto or one of: %s' "${E_LANGS[*]:-en}")"
      return 1
    fi
  elif [[ -n "${E_SET_TEXT[$k]+x}" ]]; then
    if ! _set_text_ok "$v"; then
      echo -e "  ${CR}e:${C0} $(_t '%s takes a model name, like %s' "$k" qwen2.5-coder)"
      return 1
    fi
  elif [[ -n "${E_SET_CHOICES[$k]+x}" ]]; then
    v="${v,,}"
    # yes/no among the choices: on and off work too
    [[ " ${E_SET_CHOICES[$k]} " == *" yes "* ]] && case "$v" in on|true|1) v=yes ;; off|false|0) v=no ;; esac
    if [[ " ${E_SET_CHOICES[$k]} " != *" $v "* ]]; then
      echo -e "  ${CR}e:${C0} $(_t '%s takes one of: %s' "$k" "${E_SET_CHOICES[$k]// /, }")"
      return 1
    fi
  elif [[ "$k" == simplify && ! "$v" =~ ^[0-2]$ ]] || [[ "$k" != simplify && ! "$v" =~ ^(yes|no)$ ]]; then
    if [[ "$k" == simplify ]]; then echo -e "  ${CR}e:${C0} $(_t 'simplify takes 0, 1 or 2')"
    else echo -e "  ${CR}e:${C0} $(_t '%s takes on or off' "$k")"; fi
    return 1
  fi
  if [[ "$k" == no_password ]]; then _np_set "$v" || return 1; fi
  E_SET[$k]="$v"
  settings_save
  [[ "$k" == lang ]] && { local u="$v"; [[ "$u" == auto ]] && u=$(_lang_from_env); _lang_load "$u" || true; }
  echo "  $(_t "${E_SET_LABEL[$k]}"): $(settings_value "$k")"
}

settings_menu() {
  local sel k i col
  local -a labels=()
  while true; do
    labels=(); col=$(_set_col)
    for k in "${E_SETTING_KEYS[@]}"; do
      labels+=("$(_pad "$(_t "${E_SET_LABEL[$k]}")" "$col") [$(settings_value "$k")]")
    done
    labels+=("$(_t 'Reset to defaults')" "$(_t 'Done')")
    sel=$(helper_box "e ultra: $(_t settings)" "$(_t 'Pick a setting to change it')" "${labels[@]}")
    (( sel > 0 )) || break
    i=$(( sel - 1 ))
    if (( i < ${#E_SETTING_KEYS[@]} )); then
      k="${E_SETTING_KEYS[$i]}"
      if [[ "$k" == lang ]]; then
        local -a opts=(auto "${E_LANGS[@]:-en}") o nx=0
        for o in "${!opts[@]}"; do [[ "${opts[$o]}" == "${E_SET[lang]}" ]] && nx=$(( (o + 1) % ${#opts[@]} )); done
        E_SET[lang]="${opts[$nx]}"
        local u="${E_SET[lang]}"; [[ "$u" == auto ]] && u=$(_lang_from_env)
        _lang_load "$u" || true
      elif [[ "$k" == simplify ]]; then
        E_SET[$k]=$(( (E_SET[$k] + 1) % 3 ))
      elif [[ -n "${E_SET_TEXT[$k]+x}" ]]; then
        local tv; tv=$(ask_input "$(_t 'Model name (like %s):' qwen2.5-coder)")
        tv="${tv//[[:space:]]/}"
        _set_text_ok "$tv" && E_SET[$k]="$tv"
      elif [[ -n "${E_SET_CHOICES[$k]+x}" ]]; then
        local -a ch; read -ra ch <<< "${E_SET_CHOICES[$k]}"
        local c nc=0
        for c in "${!ch[@]}"; do [[ "${ch[$c]}" == "${E_SET[$k]}" ]] && nc=$(( (c + 1) % ${#ch[@]} )); done
        E_SET[$k]="${ch[$nc]}"
      elif [[ "$k" == no_password ]]; then
        local nv=yes; [[ "${E_SET[$k]}" == yes ]] && nv=no
        _np_set "$nv" && E_SET[$k]="$nv"
      elif [[ "${E_SET[$k]}" == yes ]]; then
        E_SET[$k]=no
      else
        E_SET[$k]=yes
      fi
      settings_save
    elif (( i == ${#E_SETTING_KEYS[@]} )); then
      rm -f "$E_CONFIG"
      echo -e "  ${CG}$(_t 'Settings reset.')${C0}"
      exec bash "$SELF" ultra
    else
      break
    fi
  done
  echo -e "  ${CG}$(_t 'Saved.')${C0} ${CD}$(_t 'Change them any time with: e ultra')${C0}"
}

settings_help() {
  [[ -n "${TR[__settings_help__]-}" ]] && { echo "${TR[__settings_help__]}"; return; }
  cat <<HELP
e ultra             open the settings menu
e ultra show        list the current settings
e ultra set K V     change one (example: e ultra set simplify 1)
e ultra reset       go back to the defaults
e ultra set lang es reply in Spanish (auto follows your system)

Simplify levels:
  0 full      the command and its complete output
  1 simple    short answers, like the top 4 programs using memory
  2 simplest  like 1, and hides the command, just the plain answer
HELP
}

settings_main() {
  case "${1:-}" in
    "")                settings_menu ;;
    show|list)         settings_show ;;
    set)               settings_set "${2:-}" "${3:-}" ;;
    reset)             rm -f "$E_CONFIG"; echo -e "  ${CG}$(_t 'Settings reset to defaults.')${C0}" ;;
    help|-h|--help)    settings_help ;;
    *)                 settings_help; return 1 ;;
  esac
}
