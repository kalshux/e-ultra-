#!/usr/bin/env bash
# e-ultra/lib/plugins.sh: plugin scripts that teach e new phrases
#
# A plugin is a .sh file in one of the plugin folders. It defines a function
# named e_plugin_<something> that looks at $I (the request in lowercase) and
# $INPUT (as typed). To claim the request it sets CMD, and may set INTENT
# (start it with "plugin"), IS_DESTRUCTIVE=true (asks before running) and
# E_PLUGIN_WHY (the one-line explanation). It can use any e helper: _pkg, _q, _t.

# shellcheck disable=SC2034  # read by e after a plugin runs
E_PLUGIN_WHY=""

_plugins_load() {
  local - d f
  set +f
  local IFS=:
  for d in ${E_PLUGIN_PATH:-/usr/share/e-ultra/plugins:/etc/e-ultra/plugins:${XDG_CONFIG_HOME:-$HOME/.config}/e-ultra/plugins}; do
    [[ -d "$d" ]] || continue
    for f in "$d"/*.sh; do
      [[ -f "$f" && -r "$f" ]] || continue
      # shellcheck source=/dev/null
      source "$f" || echo -e "  ${CY:-}$(_t 'Plugin %s has an error.' "$f")${C0:-}" >&2
    done
  done
}

_plugins_run() {
  local fn
  for fn in $(compgen -A function e_plugin_); do
    "$fn" || true
    [[ -n "$CMD" ]] && return 0
  done
  return 0
}
