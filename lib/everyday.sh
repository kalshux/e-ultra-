#!/usr/bin/env bash
# e-ultra/lib/everyday.sh: everyday requests (volume, brightness, screenshots,
# timers, weather, logs, hardware...) and ways to answer system questions
# when a tool like free, ps or lscpu isn't installed: Linux keeps the same
# facts in /proc and /sys, and bash can read them.
#
# _everyday sets CMD, INTENT and the explanation (X_WHY, X_A1, X_A2) for e.
# INTENT is "x" for questions, or x-install, x-delete, x-power, x-config for
# changes, so e asks first the way the matching setting says.
# shellcheck disable=SC2034  # CMD, INTENT, X_* and IS_DESTRUCTIVE are read by e

# ── answers without the usual tools ──────────────────────────────────────────
# KiB → 1.5G, 300M
_e_hsize() {
  local k="${1:-0}"
  if (( k >= 1048576 )); then printf '%d.%dG' $(( k / 1048576 )) $(( k % 1048576 * 10 / 1048576 ))
  elif (( k >= 1024 )); then printf '%dM' $(( k / 1024 ))
  else printf '%dK' "$k"; fi
}

# memory used and total, from /proc/meminfo when free isn't there
_e_mem() {
  if command -v free &>/dev/null; then free -h; return; fi
  local k v t=0 a=0
  while read -r k v _; do
    case "$k" in MemTotal:) t=$v ;; MemAvailable:) a=$v ;; esac
  done < /proc/meminfo
  _t '%s used of %s' "$(_e_hsize $(( t - a )))" "$(_e_hsize "$t")"; echo
}

_e_uptime() {
  if command -v uptime &>/dev/null && uptime -p &>/dev/null; then uptime -p; return; fi
  local s d h m out=""
  read -r s _ < /proc/uptime; s="${s%.*}"
  d=$(( s / 86400 )); h=$(( s % 86400 / 3600 )); m=$(( s % 3600 / 60 ))
  (( d )) && out+="$d days, "
  (( h )) && out+="$h hours, "
  echo "up ${out}$m minutes"
}

_e_cores() {
  nproc 2>/dev/null && return
  local n=0 l
  while read -r l; do [[ "$l" == processor* ]] && (( n += 1 )); done < /proc/cpuinfo
  echo "$n"
}

_e_cpu() {
  if command -v lscpu &>/dev/null; then lscpu | grep -E 'Model name|^CPU\(s\)|MHz'; return; fi
  local l model=""
  while IFS= read -r l; do
    [[ "$l" == "model name"* ]] && { model="${l#*: }"; break; }
  done < /proc/cpuinfo
  echo "${model:-?} ($(_t '%s cores' "$(_e_cores)"))"
}

_e_who() {
  if command -v who &>/dev/null; then who; return; fi
  if command -v loginctl &>/dev/null; then loginctl list-sessions --no-legend; return; fi
  id -un
}

# every temperature sensor, in °C
_e_temp() {
  local z t n found=0
  for z in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp1_input; do
    [[ -r "$z" ]] || continue
    { read -r t < "$z"; } 2>/dev/null || continue
    [[ "$t" =~ ^[0-9]+$ ]] || continue
    n=$(cat "${z%/*}/type" 2>/dev/null || cat "${z%/*}/name" 2>/dev/null)
    printf '%-16s %d.%d°C\n' "${n:-sensor}" $(( t / 1000 )) $(( t % 1000 / 100 ))
    found=1
  done
  (( found )) || { _t 'No temperature sensors found. In a virtual machine that is normal.'; echo; }
}

# this computer's addresses, with or without the ip command
_e_ips() {
  if command -v ip &>/dev/null; then
    ip -brief -4 address 2>/dev/null | while read -r n _ a _; do [[ "$n" == lo ]] || echo "$n: ${a%/*}"; done
    return
  fi
  local h; h=$(hostname -I 2>/dev/null) && [[ -n "${h// /}" ]] && { printf '%s\n' $h; return; }
  local l prev="" seen=" "
  while read -r l; do
    if [[ "$l" == *"/32 host LOCAL"* && "$prev" != 127.* && "$seen" != *" $prev "* ]]; then echo "$prev"; seen+="$prev "; fi
    l="${l##*-- }"; l="${l##*|-- }"; prev="${l%% *}"
  done < /proc/net/fib_trie 2>/dev/null
  [[ "$seen" == " " ]] && { _t 'No network address. This computer is not connected to a network.'; echo; }
  return 0
}

# programs waiting for connections; without ss, the ports come from /proc/net/tcp
_e_ports() {
  if command -v ss &>/dev/null; then ss -tlnp; return; fi
  local f sl local_addr rem st port seen=" "
  for f in /proc/net/tcp /proc/net/tcp6; do
    [[ -r "$f" ]] || continue
    while read -r sl local_addr rem st _; do
      [[ "$st" == 0A ]] || continue
      port=$(( 16#${local_addr##*:} ))
      [[ "$seen" == *" $port "* ]] || { seen+="$port "; echo "port $port"; }
    done < <(tail -n +2 "$f")
  done
  [[ "$seen" == " " ]] && { _t 'Nothing is listening for connections.'; echo; }
  return 0
}

# network cards, their state and address, from /sys when ip is missing
_e_ifaces() {
  if command -v ip &>/dev/null; then ip -brief address; return; fi
  local d st
  for d in /sys/class/net/*; do
    st=$(cat "$d/operstate" 2>/dev/null)
    printf '%-12s %s\n' "${d##*/}" "${st:-?}"
  done
}

# file counts and empty folders when find is missing
_e_count_files() {
  local n=0 f
  shopt -s globstar nullglob
  for f in "${1:-.}"/**; do [[ -f "$f" ]] && (( n += 1 )); done
  echo "$n"
}
_e_empty_dirs() {
  local f
  shopt -s globstar nullglob
  for f in "${1:-.}"/**/; do
    f="${f%/}"; [[ -d "$f" ]] || continue
    local -a kids=("$f"/* "$f"/.[!.]*)
    (( ${#kids[@]} == 0 )) && echo "$f"
  done
  return 0
}

# the programs using the most memory or CPU, read from /proc when ps or awk is missing
_e_top_proc() {
  local what="${1:-mem}" n="${2:-4}" p name v k
  local -A tot=()
  if [[ "$what" == mem ]]; then
    for p in /proc/[0-9]*; do
      name=""; v=0
      while read -r k rest; do
        case "$k" in Name:) name="${rest%% *}" ;; VmRSS:) v="${rest%% *}"; break ;; esac
      done < "$p/status" 2>/dev/null
      [[ -n "$name" && "$v" != 0 ]] && tot[$name]=$(( ${tot[$name]:-0} + v ))
    done
    for name in "${!tot[@]}"; do echo "${tot[$name]} $name"; done | sort -rn | head -"$n" |
      while read -r v name; do printf '%-20s %6d MB\n' "$name" $(( v / 1024 )); done
  else
    # CPU use is ticks spent over one second
    local -A a=()
    local -a f
    for p in /proc/[0-9]*; do
      { read -ra f < "$p/stat"; } 2>/dev/null || continue
      a[${p#/proc/}]=$(( f[13] + f[14] ))
    done
    sleep 1
    local hz; hz=$(getconf CLK_TCK 2>/dev/null || echo 100)
    for p in /proc/[0-9]*; do
      { read -ra f < "$p/stat"; } 2>/dev/null || continue
      [[ -n "${a[${p#/proc/}]:-}" ]] || continue
      name="${f[1]#(}"; name="${name%)}"
      v=$(( f[13] + f[14] - a[${p#/proc/}] ))
      (( v > 0 )) && tot[$name]=$(( ${tot[$name]:-0} + v ))
    done
    for name in "${!tot[@]}"; do echo "${tot[$name]} $name"; done | sort -rn | head -"$n" |
      while read -r v name; do printf '%-20s %5d%%\n' "$name" $(( v * 100 / hz )); done
  fi
}

# ── hardware ─────────────────────────────────────────────────────────────────
_e_gpu() {
  local d v name found=0 out=""
  command -v lspci &>/dev/null && out=$(lspci 2>/dev/null | grep -iE 'vga|3d|display')
  [[ -n "$out" ]] && { echo "$out"; return; }
  for d in /sys/class/drm/card[0-9]; do
    [[ -r "$d/device/vendor" ]] || continue
    read -r v < "$d/device/vendor"
    case "$v" in 0x10de) name=NVIDIA ;; 0x1002) name=AMD ;; 0x8086) name=Intel ;; *) name="$v" ;; esac
    echo "${d##*/}: $name"; found=1
  done
  (( found )) || { _t 'No graphics card found.'; echo; }
}

_e_usb() {
  if command -v lsusb &>/dev/null; then lsusb; return; fi
  local d m p found=0
  for d in /sys/bus/usb/devices/*; do
    [[ -r "$d/product" ]] || continue
    m=$(cat "$d/manufacturer" 2>/dev/null); p=$(cat "$d/product" 2>/dev/null)
    echo "${m:+$m }$p"; found=1
  done
  (( found )) || { _t 'No USB devices found.'; echo; }
}

_e_resolution() {
  local d m found=0
  if _e_hypr; then _e_monitors; return; fi
  for d in /sys/class/drm/*-*; do
    [[ "$(cat "$d/status" 2>/dev/null)" == connected ]] || continue
    { read -r m < "$d/modes"; } 2>/dev/null || continue
    echo "${d##*/card[0-9]-}: $m"; found=1
  done
  (( found )) && return
  if command -v xrandr &>/dev/null; then xrandr --current | grep -E ' connected|\*'; return; fi
  _t 'No screen found.'; echo
}

_e_disk_health() {
  if ! command -v smartctl &>/dev/null; then
    _t 'Checking disk health needs smartctl. Get it with: e install smartmontools'; echo; return 1
  fi
  local d
  for d in /sys/block/*; do
    case "${d##*/}" in loop*|ram*|zram*|sr*|dm-*) continue ;; esac
    echo "/dev/${d##*/}:"; sudo smartctl -H "/dev/${d##*/}" | grep -iE 'result|status' || true
  done
}

# ── sound, screen, screenshots ───────────────────────────────────────────────
# the command _e_volume, _e_brightness or _e_screenshot runs here, to show it
_e_tool_show() {
  local what="$1" a="${2:-}" n="${3:-}"
  case "$what" in
    volume)
      if command -v wpctl &>/dev/null; then
        case "$a" in up) echo "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 10%+" ;; down) echo "wpctl set-volume @DEFAULT_AUDIO_SINK@ 10%-" ;;
          mute) echo "wpctl set-mute @DEFAULT_AUDIO_SINK@ 1" ;; unmute) echo "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0" ;; set) echo "wpctl set-volume @DEFAULT_AUDIO_SINK@ $n%" ;; esac
      elif command -v pactl &>/dev/null; then
        case "$a" in up) echo "pactl set-sink-volume @DEFAULT_SINK@ +10%" ;; down) echo "pactl set-sink-volume @DEFAULT_SINK@ -10%" ;;
          mute) echo "pactl set-sink-mute @DEFAULT_SINK@ 1" ;; unmute) echo "pactl set-sink-mute @DEFAULT_SINK@ 0" ;; set) echo "pactl set-sink-volume @DEFAULT_SINK@ $n%" ;; esac
      elif command -v amixer &>/dev/null; then
        case "$a" in up) echo "amixer sset Master 10%+" ;; down) echo "amixer sset Master 10%-" ;; set) echo "amixer sset Master $n%" ;; *) echo "amixer sset Master $a" ;; esac
      else echo "wpctl, pactl or amixer"; fi ;;
    brightness)
      if command -v brightnessctl &>/dev/null; then
        case "$a" in up) echo "brightnessctl set 10%+" ;; down) echo "brightnessctl set 10%-" ;; set) echo "brightnessctl set $n%" ;; esac
      else echo "/sys/class/backlight/*/brightness"; fi ;;
    screenshot)
      # the same order _e_screenshot tries them in
      # shellcheck disable=SC2088  # shown to people, not expanded
      local shot='~/Pictures/Screenshot-….png'
      if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v grim &>/dev/null; then echo "grim $shot"
      elif command -v gnome-screenshot &>/dev/null; then echo "gnome-screenshot -f $shot"
      elif command -v spectacle &>/dev/null; then echo "spectacle -b -n -f -o $shot"
      elif [[ -n "${DISPLAY:-}" ]] && command -v scrot &>/dev/null; then echo "scrot $shot"
      elif [[ -n "${DISPLAY:-}" ]] && command -v import &>/dev/null; then echo "import -window root $shot"
      else echo "grim, gnome-screenshot, spectacle or scrot"; fi ;;
  esac
}

# _e_volume up|down|mute|unmute|set N
_e_volume() {
  local a="$1" n="${2:-}"
  if command -v wpctl &>/dev/null; then
    case "$a" in
      up) wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 10%+ ;;
      down) wpctl set-volume @DEFAULT_AUDIO_SINK@ 10%- ;;
      mute) wpctl set-mute @DEFAULT_AUDIO_SINK@ 1 ;;
      unmute) wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 ;;
      set) wpctl set-volume @DEFAULT_AUDIO_SINK@ "$n%" ;;
    esac
    wpctl get-volume @DEFAULT_AUDIO_SINK@
  elif command -v pactl &>/dev/null; then
    case "$a" in
      up) pactl set-sink-volume @DEFAULT_SINK@ +10% ;;
      down) pactl set-sink-volume @DEFAULT_SINK@ -10% ;;
      mute) pactl set-sink-mute @DEFAULT_SINK@ 1 ;;
      unmute) pactl set-sink-mute @DEFAULT_SINK@ 0 ;;
      set) pactl set-sink-volume @DEFAULT_SINK@ "$n%" ;;
    esac
    pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | head -1
  elif command -v amixer &>/dev/null; then
    case "$a" in
      up) amixer -q sset Master 10%+ ;;
      down) amixer -q sset Master 10%- ;;
      mute) amixer -q sset Master mute ;;
      unmute) amixer -q sset Master unmute ;;
      set) amixer -q sset Master "$n%" ;;
    esac
    amixer sget Master | grep -m1 -o '\[[0-9]*%\]'
  else
    _t 'Changing the volume needs PipeWire, PulseAudio or ALSA tools. Get them with: e install wireplumber'; echo; return 1
  fi
}

# _e_brightness up|down|set N
_e_brightness() {
  local a="$1" n="${2:-}"
  if command -v brightnessctl &>/dev/null; then
    case "$a" in up) brightnessctl -q set 10%+ ;; down) brightnessctl -q set 10%- ;; set) brightnessctl -q set "$n%" ;; esac
    echo "$(( $(brightnessctl get) * 100 / $(brightnessctl max) ))%"
    return
  fi
  local b; b=$(ls -d /sys/class/backlight/* 2>/dev/null | head -1)
  if [[ -z "$b" ]]; then _t "This screen's brightness can't be changed from here (no backlight found)."; echo; return 1; fi
  local max cur new
  read -r max < "$b/max_brightness"; read -r cur < "$b/brightness"
  case "$a" in
    up) new=$(( cur + max / 10 )) ;; down) new=$(( cur - max / 10 )) ;; set) new=$(( max * n / 100 )) ;;
  esac
  (( new > max )) && new=$max; (( new < 1 )) && new=1
  echo "$new" | sudo tee "$b/brightness" >/dev/null && echo "$(( new * 100 / max ))%"
}

_e_screenshot() {
  local dir="${XDG_PICTURES_DIR:-$HOME/Pictures}" f
  mkdir -p "$dir"; f="$dir/Screenshot-$(date +%Y-%m-%d-%H%M%S).png"
  if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v grim &>/dev/null; then grim "$f"
  elif command -v gnome-screenshot &>/dev/null; then gnome-screenshot -f "$f"
  elif command -v spectacle &>/dev/null; then spectacle -b -n -f -o "$f"
  elif [[ -n "${DISPLAY:-}" ]] && command -v scrot &>/dev/null; then scrot "$f"
  elif [[ -n "${DISPLAY:-}" ]] && command -v import &>/dev/null; then import -window root "$f"
  else _t 'Taking a screenshot needs a screenshot tool. Get one with: e install grim (Wayland) or e install scrot (X11)'; echo; return 1
  fi && { _t 'Saved to %s' "$f"; echo; }
}

# ── network ──────────────────────────────────────────────────────────────────
_e_dns() {
  if command -v resolvectl &>/dev/null && resolvectl dns &>/dev/null; then resolvectl dns | grep -v ': *$'; return; fi
  grep '^nameserver' /etc/resolv.conf 2>/dev/null
}

# Websites e asks things: each has another one to ask, so e keeps working when
# one of them closes, and a page that isn't the answer (an error page) is no answer.

# _e_get URL [SECONDS]: what URL answers, or nothing when it doesn't
_e_get() { curl -fsS -m "${2:-10}" --connect-timeout 5 "$1" 2>/dev/null; }

# _e_urlq TEXT: TEXT for a web address ("são paulo" is s%C3%A3o%20paulo)
_e_urlq() {
  local LC_ALL=C s="$1" o="" c i
  for (( i = 0; i < ${#s}; i++ )); do
    c="${s:i:1}"
    case "$c" in [A-Za-z0-9.~_-]) o+="$c" ;; *) printf -v c '%%%02X' "'$c"; o+="$c" ;; esac
  done
  printf '%s' "$o"
}

_e_speedtest() {
  command -v curl &>/dev/null || { _t 'Downloading needs curl. Get it with: e install curl'; echo; return 1; }
  local u r bps size
  for u in 'https://speed.cloudflare.com/__down?bytes=25000000' 'https://proof.ovh.net/files/100Mb.dat' \
           'https://fsn1-speed.hetzner.com/100MB.bin'; do
    # a slow line runs out of the 30 seconds, but what came in still tells the speed
    r=$(curl -fs -o /dev/null -m 30 --connect-timeout 5 -r 0-24999999 -w '%{speed_download} %{size_download}' "$u" 2>/dev/null) || true
    read -r bps size <<< "$r"
    bps="${bps%.*}"; size="${size%.*}"
    [[ "$bps" =~ ^[0-9]+$ && "$size" =~ ^[0-9]+$ ]] || continue
    # an error page is a few kilobytes: no speed in that
    (( bps > 0 && size >= 1000000 )) || continue
    _t 'Download speed: %s Mbit/s' "$(( bps * 8 / 1000000 ))"; echo
    return 0
  done
  _t "Can't reach the speed test. Are you online?"; echo
  return 1
}

# the address the internet sees this computer as
_e_public_ip() {
  command -v curl &>/dev/null || { _t 'Downloading needs curl. Get it with: e install curl'; echo; return 1; }
  local u ip
  for u in https://ifconfig.me https://api.ipify.org https://icanhazip.com https://checkip.amazonaws.com; do
    ip=$(_e_get "$u" 8) || continue
    ip="${ip//[[:space:]]/}"
    if [[ "$ip" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ || "$ip" =~ ^[0-9A-Fa-f]{0,4}(:[0-9A-Fa-f]{0,4}){2,7}$ ]]; then
      echo "$ip"; return 0
    fi
  done
  _t "Can't find out your public IP address. Are you online?"; echo
  return 1
}

# _e_tz_city: the city in this computer's time zone ("Europe/Paris" is Paris)
_e_tz_city() {
  local z="${TZ:-}"
  [[ -n "$z" ]] || z=$(timedatectl show -p Timezone --value 2>/dev/null) || z=""
  if [[ -z "$z" ]]; then z=$(readlink /etc/localtime 2>/dev/null) || z=""; z="${z#*zoneinfo/}"; fi
  z="${z#:}"
  # UTC and the like are no place
  [[ "$z" == */* && "$z" != Etc/* ]] || return 1
  z="${z##*/}"; printf '%s' "${z//_/ }"
}

# _e_weather [PLACE]: from wttr.in; when it doesn't answer, from Open-Meteo,
# for PLACE or the city of the time zone
_e_weather() {
  command -v curl &>/dev/null || { _t 'Downloading needs curl. Get it with: e install curl'; echo; return 1; }
  local place="$1" out j re lat="" lon="" name="" temp="" code="" icon=""
  out=$(_e_get "https://wttr.in/$(_e_urlq "$place")?format=3") || out=""
  # its answer is one short line: "Paris: ☀️ +20°C"
  if [[ "$out" == *°* && "$out" != *'<'* && ${#out} -lt 120 ]]; then printf '%s\n' "${out%$'\n'}"; return 0; fi
  [[ -n "$place" ]] || place=$(_e_tz_city) || place=""
  if [[ -n "$place" ]]; then
    j=$(_e_get "https://geocoding-api.open-meteo.com/v1/search?count=1&name=$(_e_urlq "$place")") || j=""
    re='"name":"([^"]+)"';           [[ "$j" =~ $re ]] && name="${BASH_REMATCH[1]}"
    re='"latitude":(-?[0-9.]+)';     [[ "$j" =~ $re ]] && lat="${BASH_REMATCH[1]}"
    re='"longitude":(-?[0-9.]+)';    [[ "$j" =~ $re ]] && lon="${BASH_REMATCH[1]}"
  fi
  if [[ -n "$lat" && -n "$lon" ]]; then
    j=$(_e_get "https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,weather_code") || j=""
    # the numbers come after "current":{ (before it are the units)
    j="${j#*\"current\":\{}"
    re='"temperature_2m":(-?[0-9.]+)'; [[ "$j" =~ $re ]] && temp="${BASH_REMATCH[1]}"
    re='"weather_code":([0-9]+)';      [[ "$j" =~ $re ]] && code="${BASH_REMATCH[1]}"
  fi
  if [[ -z "$temp" ]]; then _t "Can't reach the weather service. Are you online?"; echo; return 1; fi
  case "$code" in
    0|1) icon="☀️" ;; 2) icon="⛅️" ;; 3) icon="☁️" ;; 45|48) icon="🌫" ;;
    51|53|55|56|57|80|81|82) icon="🌦" ;; 61|63|65|66|67) icon="🌧" ;;
    71|73|75|77|85|86) icon="🌨" ;; 95|96|99) icon="⛈" ;;
  esac
  temp=$(LC_ALL=C printf '%+.0f' "$temp"); [[ "$temp" == -0 ]] && temp=+0
  printf '%s: %s%s°C\n' "${name:-$place}" "${icon:+$icon }" "$temp"
}

# ── files ────────────────────────────────────────────────────────────────────
# files with the same contents, grouped
_e_dupes() {
  local dir="${1:-.}" sum
  sum=sha256sum; command -v "$sum" &>/dev/null || sum=md5sum
  local out
  out=$({
    if command -v find &>/dev/null; then
      find "$dir" -type f -size +0 -not -path '*/.*' -print0 2>/dev/null | xargs -0 -r "$sum" 2>/dev/null
    else
      local f; shopt -s globstar nullglob
      for f in "$dir"/**; do if [[ -f "$f" && -s "$f" ]]; then "$sum" "$f"; fi; done
    fi
  } | sort | uniq -w32 --all-repeated=separate)
  if [[ -z "$out" ]]; then _t 'No duplicate files found.'; echo; return 0; fi
  while IFS= read -r l; do echo "${l:66}"; done <<< "$out"
}

# ── writing an ISO to a USB drive ────────────────────────────────────────────
# Only drives the kernel calls removable (or that sit on USB) are offered, and
# never the one the system runs from, so a typo can't erase your own disk.
_e_usb_drives() {
  local d n
  local -; set +f   # e matches with globbing off
  for d in "${E_SYS_BLOCK:-/sys/block}"/*; do
    n="${d##*/}"
    case "$n" in loop*|ram*|zram*|sr*|dm-*|md*|nbd*|fd*) continue ;; esac
    if [[ "$(cat "$d/removable" 2>/dev/null)" == 1 ]] || [[ "$(readlink -f "$d" 2>/dev/null)" == */usb* ]]; then echo "$n"; fi
  done
}
# "SanDisk Ultra, 32 GB"
_e_drive_info() {
  local d="${E_SYS_BLOCK:-/sys/block}/$1" model="" vendor="" sz=0
  { read -r model < "$d/device/model"; } 2>/dev/null || true
  { read -r vendor < "$d/device/vendor"; } 2>/dev/null || true
  { read -r sz < "$d/size"; } 2>/dev/null || true
  model="${model%"${model##*[![:space:]]}"}"; vendor="${vendor%"${vendor##*[![:space:]]}"}"
  [[ -n "$model" ]] || model="${vendor:-USB drive}"
  echo "$model, $(( sz * 512 / 1000000000 )) GB"
}
# is the system running from this drive (/, /boot or /nix on one of its partitions)?
_e_drive_busy() {
  local dev mp _r
  while read -r dev mp _r; do
    [[ "$dev" == "/dev/$1"* ]] || continue
    case "$mp" in /|/boot|/boot/*|/nix|/nix/*|/usr|/home) return 0 ;; esac
  done < "${E_PROC_MOUNTS:-/proc/mounts}"
  return 1
}
_e_burn() {
  local iso="$1" dev="$2" d mp _r
  [[ -f "$iso" ]] || { _t "Can't find %s." "$iso"; echo; return 1; }
  # a drive that's in use can't be written: unmount its partitions first
  while read -r d mp _r; do
    [[ "$d" == "$dev"* ]] && { _e_sudo umount "$d" || return 1; }
  done < "${E_PROC_MOUNTS:-/proc/mounts}"
  _e_sudo dd if="$iso" of="$dev" bs=4M status=progress conv=fsync oflag=direct || return 1
  sync
  echo "  $(_t 'Done. You can unplug the USB drive now.')"
}
# run as root: directly when we are root, else through sudo, doas or run0
# (lib/distro.sh has the same, this is for when this file is used alone)
declare -f _e_sudo &>/dev/null || _e_sudo() {
  if (( EUID == 0 )); then "$@"
  elif type -P sudo &>/dev/null; then sudo "$@"
  elif type -P doas &>/dev/null; then doas "$@"
  elif type -P run0 &>/dev/null; then run0 "$@"
  else "$@"; fi
}

# _ev_burn ISO TARGET: checks, then sets CMD; TARGET is "usb" or /dev/NAME
# ISO and IMG files in Downloads and the current folder, newest first
_e_iso_files() {
  local -; set +f
  local dl f; dl=$(_xdg DOWNLOAD Downloads 2>/dev/null) || dl="$HOME/Downloads"
  local -a where=("$dl"/*.iso "$dl"/*.img)
  [[ "$PWD" -ef "$dl" ]] || where+=("$PWD"/*.iso "$PWD"/*.img)
  local -a isofiles=()
  for f in "${where[@]}"; do [[ -f "$f" ]] && isofiles+=("$f"); done
  (( ${#isofiles[@]} )) && ls -t -- "${isofiles[@]}" 2>/dev/null | head -20
}
# _e_iso_path FILE: sets _E_ISO to the file's full path, or says it can't find it
_e_iso_path() {
  local d
  _E_ISO=$(_path "$1")
  if [[ ! -f "$_E_ISO" && "$1" != */* ]]; then
    # a file named alone is usually a download
    d=$(_xdg DOWNLOAD Downloads 2>/dev/null) || d="$HOME/Downloads"
    [[ -f "$d/$1" ]] && _E_ISO="$d/$1"
  fi
  if [[ ! -f "$_E_ISO" ]]; then echo -e "  ${CR}e:${C0} $(_t "Can't find %s." "$1")"; exit 1; fi
}
# virtual machines live in lib/vm.sh, loaded when a request is about one
_e_vm_lib() { declare -f _ev_vm &>/dev/null || source "$_E_LIB_DIR/vm.sh"; }
_ev_burn() {
  local iso target="$2" name="" n d list=""
  local -a drives
  if [[ -z "$1" ]]; then
    # no file named: pick one from a menu
    local -a isos=()
    mapfile -t isos < <(_e_iso_files)
    if (( ${#isos[@]} == 0 )); then echo -e "  ${CR}e:${C0} $(_t 'No ISO files in Downloads or this folder. Say which one, like: e burn ~/linux.iso to usb')"; exit 1; fi
    if (( ${#isos[@]} == 1 )) || $DRY_RUN; then set -- "${isos[0]}" "$2"
    else
      local -a short=()
      for d in "${isos[@]}"; do short+=("$(_human_path "$d")"); done
      n=$(helper_box "e: burn" "$(_t 'Which file should go on the USB drive?')" "${short[@]}")
      (( n > 0 )) || { echo "   $(_t 'Cancelled. Nothing was changed.')"; exit 0; }
      set -- "${isos[n-1]}" "$2"
    fi
  fi
  _e_iso_path "$1"; iso="$_E_ISO"
  mapfile -t drives < <(_e_usb_drives)
  if [[ "$target" == /dev/* ]]; then
    name="${target#/dev/}"
    if [[ " ${drives[*]} " != *" $name "* ]]; then
      echo -e "  ${CR}e:${C0} $(_t '%s is not a USB drive. e only writes to USB drives, so it never erases a disk you use.' "$target")"; exit 1
    fi
  else
    local -a free=()
    for n in "${drives[@]}"; do _e_drive_busy "$n" || free+=("$n"); done
    if (( ${#drives[@]} == 0 )); then echo -e "  ${CR}e:${C0} $(_t 'No USB drive found. Plug one in and try again.')"; exit 1; fi
    if (( ${#free[@]} == 0 )); then echo -e "  ${CR}e:${C0} $(_t "%s is the drive this system is running from. e won't erase it." "/dev/${drives[0]}")"; exit 1; fi
    if (( ${#free[@]} > 1 )); then
      if $DRY_RUN; then
        for d in "${free[@]}"; do list+="${list:+, }/dev/$d ($(_e_drive_info "$d"))"; done
        echo -e "  ${CY}$(_t 'More than one USB drive is plugged in: %s. Say which one, like: e burn %s to %s' "$list" "$1" "/dev/${free[0]}")${C0}"; exit 1
      fi
      # more than one: let them pick from a menu
      local -a labels=()
      for d in "${free[@]}"; do labels+=("/dev/$d   $(_e_drive_info "$d")"); done
      n=$(helper_box "e: burn" "$(_t 'Which USB drive should %s go on?' "${iso##*/}")" "${labels[@]}")
      (( n > 0 )) || { echo "   $(_t 'Cancelled. Nothing was changed.')"; exit 0; }
      name="${free[n-1]}"
    else
      name="${free[0]}"
    fi
  fi
  if _e_drive_busy "$name"; then echo -e "  ${CR}e:${C0} $(_t "%s is the drive this system is running from. e won't erase it." "/dev/$name")"; exit 1; fi
  CMD="_e_burn $(_q "$iso") /dev/$name"
  X_SHOW="sudo dd if=$(_q "$iso") of=/dev/$name bs=4M status=progress conv=fsync oflag=direct"
  INTENT="x-burn"; IS_DESTRUCTIVE=true
  _X 'Writes %s to %s. Everything on that drive is erased.' "${iso##*/}" "$(_e_drive_info "$name") (/dev/$name)"
}

# ── reminders ────────────────────────────────────────────────────────────────
# _e_timer SECONDS MESSAGE: a pop-up (or a beep) later, without holding the terminal
_e_timer() {
  local s="$1" msg="${2:-}"
  [[ -n "$msg" ]] || msg=$(_t "Time's up!")
  ( sleep "$s"
    if declare -f _win_popup &>/dev/null && _e_on_windows; then _win_popup "$msg"
    elif command -v notify-send &>/dev/null; then notify-send -u critical "e ultra" "$msg"
    elif _e_hypr; then hyprctl notify 1 10000 0 "$msg"
    else printf '\a\n  %s\n' "$msg" > /dev/tty 2>/dev/null; fi ) >/dev/null 2>&1 &
  disown 2>/dev/null || true
  _t 'Timer set.'; echo
}

# ── Hyprland and other Wayland desktops ──────────────────────────────────────
_e_hypr() { [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl &>/dev/null; }
_e_sway() { [[ -n "${SWAYSOCK:-}" ]] && command -v swaymsg &>/dev/null; }
_e_kde()   { [[ "${XDG_CURRENT_DESKTOP:-}" == *KDE* ]]; }
_e_gnome() { [[ "${XDG_CURRENT_DESKTOP:-}" == *GNOME* ]] && command -v gsettings &>/dev/null; }
# where the desktop-only commands work, or a message saying where they do
_e_need_wm() {
  _e_hypr || _e_sway && return 0
  _t 'This works on Hyprland and Sway. Your desktop is %s.' "${XDG_CURRENT_DESKTOP:-?}"; echo; return 1
}

_e_lock_show() {
  if _e_hypr && command -v hyprlock &>/dev/null; then echo "hyprlock"
  elif _e_sway && command -v swaylock &>/dev/null; then echo "swaylock -f"
  else echo "loginctl lock-session"; fi
}
_e_lock() {
  if _e_hypr && command -v hyprlock &>/dev/null; then pidof hyprlock &>/dev/null || hyprlock
  elif _e_sway && command -v swaylock &>/dev/null; then swaylock -f
  elif _e_hypr && ! pidof hypridle &>/dev/null; then
    _t 'Hyprland needs a lock screen for this. Get one with: e install hyprlock'; echo; return 1
  else loginctl lock-session; fi
}

_e_workspace() {
  _e_need_wm || return 1
  if _e_hypr; then hyprctl -q dispatch "$1" "$2"
  elif [[ "$1" == workspace ]]; then swaymsg -q workspace number "$2"
  else swaymsg -q move container to workspace number "$2"; fi
}

# open windows, one per line: workspace, app, title
_e_windows() {
  _e_need_wm || return 1
  if ! _e_hypr; then
    swaymsg -t get_tree | grep -oE '"(app_id|class)": *"[^"]+"' | sed -E 's/"(app_id|class)": *//; s/"//g' | sort | uniq -c | while read -r c w; do printf '  %-20s %s\n' "$w" "$( (( c > 1 )) && echo "×$c")"; done
    return
  fi
  local line ws="" cls="" title="" n=0
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
      workspace:*) ws="${line#workspace: }"; ws="${ws%% *}" ;;
      class:*)     cls="${line#class: }" ;;
      title:*)     title="${line#title: }" ;;
      "")          [[ -n "$cls" ]] && { printf '  %-3s %-18s %s\n' "$ws" "$cls" "$title"; n=$((n+1)); }; ws=""; cls=""; title="" ;;
    esac
  done < <(hyprctl clients; echo)
  (( n )) || { _t 'No windows are open.'; echo; }
}

# keybinds as "SUPER + Q  exec kitty"
_e_binds() {
  _e_need_wm || return 1
  if ! _e_hypr; then grep -E '^\s*bindsym' "${XDG_CONFIG_HOME:-$HOME/.config}/sway/config" 2>/dev/null | sed 's/^\s*bindsym\s*//'; return; fi
  local line mm=0 key="" d="" arg="" mods
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
      modmask:*)    mm="${line#modmask: }" ;;
      key:*)        key="${line#key: }" ;;
      dispatcher:*) d="${line#dispatcher: }" ;;
      arg:*)        arg="${line#arg: }" ;;
      "") if [[ -n "$d" ]]; then
            mods=""
            (( mm & 64 )) && mods+="SUPER + "; (( mm & 4 )) && mods+="CTRL + "
            (( mm & 8 )) && mods+="ALT + ";    (( mm & 1 )) && mods+="SHIFT + "
            printf '  %-24s %s %s\n' "$mods${key:-?}" "$d" "$arg"
          fi; mm=0; key=""; d=""; arg="" ;;
    esac
  done < <(hyprctl binds; echo)
}

# ── window commands: Hyprland, Sway, or wmctrl on X11 ────────────────────────
# which backend moves windows here
_e_wm() {
  if declare -f _e_on_windows &>/dev/null && _e_on_windows; then echo win
  elif _e_hypr; then echo hypr
  elif _e_sway; then echo sway
  elif [[ -n "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]] && command -v wmctrl &>/dev/null; then echo x11
  else return 1; fi
}
_e_wm_none() {
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    _t "Your desktop (%s on Wayland) doesn't let programs move other windows. Use its keyboard shortcuts, or Hyprland or Sway." "${XDG_CURRENT_DESKTOP:-?}"
  else
    _t 'Moving windows needs wmctrl. Get it with: e install wmctrl'
  fi
  echo; return 1
}
# the window class (Hyprland, X11) or app_id (Sway) of a running app, matched loosely
_e_win_find() {
  local want="${1,,}" c
  want="${want// /}"
  case "$(_e_wm)" in
    hypr) while IFS= read -r c; do c="${c#*class: }"; [[ "${c,,}" == *"$want"* ]] && { echo "$c"; return 0; }; done < <(hyprctl clients | grep -E '^\s*class: ') ;;
    # Sway: "app_id=foot" for Wayland apps, "class=Firefox" for X11 ones
    sway) while IFS= read -r c; do [[ "${c#*=}" != null && "${c,,}" == *"$want"* ]] && { echo "$c"; return 0; }; done < <(swaymsg -t get_tree | grep -oE '"(app_id|class)": *"[^"]+"' | sed -E 's/"(app_id|class)": *"([^"]*)"/\1=\2/') ;;
    win)  c=$(_win_exe "$1"); _w tasklist /FO CSV /NH 2>/dev/null | grep -qiF "\"$c\"" && { echo "${c%.[eE][xX][eE]}"; return 0; } ;;
    x11)  while read -r _ _ c _; do [[ "${c,,}" == *"$want"* ]] && { echo "${c#*.}"; return 0; }; done < <(wmctrl -lx) ;;
  esac
  return 1
}
# the command for a window action. ACTION: fullscreen maximize float pin center focus close left right up down ws:N
_e_win_cmd() {
  local act="$1" app="${2:-}" wm sel=""
  wm=$(_e_wm) || { echo ""; return 1; }
  case "$wm" in
    hypr)
      [[ -n "$app" ]] && sel="'class:^($app)\$'"
      case "$act" in
        fullscreen) echo "hyprctl dispatch ${sel:+focuswindow $sel && hyprctl dispatch }fullscreen 0" ;;
        maximize)   echo "hyprctl dispatch ${sel:+focuswindow $sel && hyprctl dispatch }fullscreen 1" ;;
        float)  echo "hyprctl dispatch togglefloating${sel:+ $sel}" ;;
        pin)    echo "hyprctl dispatch ${sel:+focuswindow $sel && hyprctl dispatch }pin" ;;
        center) echo "hyprctl dispatch ${sel:+focuswindow $sel && hyprctl dispatch }centerwindow" ;;
        focus)  echo "hyprctl dispatch focuswindow $sel" ;;
        close)  echo "hyprctl dispatch closewindow $sel" ;;
        left|right|up|down) echo "hyprctl dispatch movewindow ${act:0:1}" ;;
        ws:*)   echo "hyprctl dispatch movetoworkspacesilent ${act#ws:}${sel:+,$sel}" ;;
      esac ;;
    sway)
      [[ -n "$app" ]] && sel="[${app%%=*}=\"^${app#*=}\$\"] "
      case "$act" in
        fullscreen) echo "swaymsg '${sel}fullscreen toggle'" ;;
        maximize)   echo "swaymsg '${sel}fullscreen toggle'" ;;
        float)  echo "swaymsg '${sel}floating toggle'" ;;
        pin)    echo "swaymsg '${sel}sticky toggle'" ;;
        center) echo "swaymsg '${sel}move position center'" ;;
        focus)  echo "swaymsg '${sel}focus'" ;;
        close)  echo "swaymsg '${sel}kill'" ;;
        left|right|up|down) echo "swaymsg 'move $act'" ;;
        ws:*)   echo "swaymsg '${sel}move container to workspace number ${act#ws:}'" ;;
      esac ;;
    win)
      case "$act" in fullscreen|maximize|focus|close) echo "_win_window $act${app:+ $(_q "$app")}" ;; *) return 1 ;; esac ;;
    x11)
      local r=":ACTIVE:" x=""; [[ -n "$app" ]] && { r="$app"; x=" -x"; }
      case "$act" in
        fullscreen) echo "wmctrl$x -r $r -b toggle,fullscreen" ;;
        maximize)   echo "wmctrl$x -r $r -b toggle,maximized_vert,maximized_horz" ;;
        pin)    echo "wmctrl$x -r $r -b toggle,above,sticky" ;;
        focus)  echo "wmctrl -x -a $app" ;;
        close)  echo "wmctrl -x -c $app" ;;
        ws:*)   echo "wmctrl$x -r $r -t $(( ${act#ws:} - 1 ))" ;;
        *)      return 1 ;;
      esac ;;
  esac
}
# what is left of a window request once the action words are gone: the app, if any
_ev_win_app() {
  local w out=""
  for w in $1; do
    case "$w" in
      make|put|set|toggle|turn|go|this|the|my|a|window|app|in|into|to|it|please|mode|on|off|full|screen|fullscreen|maximize|maximise|maximized|maximised|float|floating|unfloat|tile|tiled|pin|always|top|keep|stay|be|of|center|centre|middle|focus|switch|bring|up|show|me|close|move|send|workspace|left|right|down|[0-9]|[0-9][0-9]) ;;
      해줘|해|줘) ;;   # Korean "do it", left after translating
      *) out+="${out:+ }$w" ;;
    esac
  done
  echo "$out"
}
# _ev_win ACTION "input": sets CMD for a window request, or returns 1 when it isn't one
_ev_win() {
  local act="$1" app cls="" c
  app=$(_ev_win_app "$2")
  if ! _e_wm >/dev/null; then
    # focusing or closing an app by name means something else without a window manager
    [[ "$act" == focus || "$act" == close || -n "$app" && "$act" == ws:* ]] && return 1
    CMD="_e_wm_none"; INTENT="x"; X_SHOW="hyprctl, swaymsg or wmctrl"; _X 'Changes a window.'; return 0
  fi
  if [[ -n "$app" ]] && ! cls=$(_e_win_find "$app"); then
    # "focus downloads" or "close the door window" may mean something else: let other rules try
    [[ "$act" == focus || "$act" == close ]] && return 1
    CMD="echo $(_q "$(_t 'No open window matches %s.' "$app")")"; INTENT="x"; _X 'Changes a window.'
    case "$(_e_wm)" in hypr) X_SHOW="hyprctl clients" ;; sway) X_SHOW="swaymsg -t get_tree" ;; win) X_SHOW="tasklist" ;; *) X_SHOW="wmctrl -lx" ;; esac
    return 0
  fi
  [[ "$act" == focus || "$act" == close ]] && [[ -z "$cls" ]] && return 1
  c=$(_e_win_cmd "$act" "$cls") || c=""
  if [[ -z "$c" ]]; then
    CMD="echo $(_q "$(_t 'Floating, centering and moving windows one spot over only work on Hyprland and Sway.')")"; INTENT="x"; _X 'Changes a window.'; X_SHOW="hyprctl or swaymsg"; return 0
  fi
  CMD="$c"; INTENT="x"
  [[ "$c" == _win_window* ]] && X_SHOW=$(_win_window_show "$act" "$cls")
  local who; who="${cls#*=}"; [[ -n "$who" ]] || who=$(_t 'this window')
  case "$act" in
    fullscreen) _X 'Makes %s fullscreen, or back to normal if it already is.' "$who" ;;
    maximize)   _X 'Maximizes %s, or puts it back if it already is.' "$who" ;;
    float)      _X 'Makes %s float above the others, or puts it back in the tiles.' "$who" ;;
    pin)        _X 'Keeps %s on top and on every workspace, or stops.' "$who" ;;
    center)     _X 'Moves %s to the middle of the screen.' "$who" ;;
    focus)      _X 'Switches to the %s window.' "$who" ;;
    close)      _X 'Closes the %s window, the same as clicking its X.' "$who" ;;
    left|right|up|down) _X 'Moves this window one spot over.' ;;
    ws:*)       _X 'Moves %s to workspace %s.' "$who" "${act#ws:}" ;;
  esac
}

_e_shot_show() {
  # shellcheck disable=SC2088  # shown to people, not expanded
  case "$1" in
    area) echo 'grim -g "$(slurp)" ~/Pictures/Screenshot-….png' ;;
    clip) echo 'grim - | wl-copy' ;;
  esac
}
# _e_shot area|clip
_e_shot() {
  if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then _t 'This needs a Wayland desktop.'; echo; return 1; fi
  local t
  for t in grim $([[ "$1" == area ]] && echo slurp) $([[ "$1" == clip ]] && echo wl-copy); do
    command -v "$t" &>/dev/null && continue
    [[ "$t" == wl-copy ]] && t=wl-clipboard
    _t 'This needs %s. Get it with: e install %s' "$t" "$t"; echo; return 1
  done
  if [[ "$1" == clip ]]; then grim - | wl-copy && { _t 'Copied a screenshot to the clipboard.'; echo; }; return; fi
  local dir="${XDG_PICTURES_DIR:-$HOME/Pictures}" f g
  mkdir -p "$dir"; f="$dir/Screenshot-$(date +%Y-%m-%d-%H%M%S).png"
  _t 'Drag over the part of the screen you want.'; echo
  g=$(slurp) || return 1
  grim -g "$g" "$f" && { _t 'Saved to %s' "$f"; echo; }
}

_e_wallpaper_show() {
  if command -v swww &>/dev/null; then echo "swww img $1"
  elif pidof hyprpaper &>/dev/null; then echo "hyprctl hyprpaper reload ,$1"
  elif command -v swaybg &>/dev/null && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then echo "swaybg -m fill -i $1"
  elif _e_kde && command -v plasma-apply-wallpaperimage &>/dev/null; then echo "plasma-apply-wallpaperimage $1"
  elif _e_gnome; then echo "gsettings set org.gnome.desktop.background picture-uri file://$1"
  else echo "swww, hyprpaper or swaybg"; fi
}
_e_wallpaper() {
  local f="$1"
  [[ -f "$f" ]] || { _t "Can't find %s." "$f"; echo; return 1; }
  if command -v swww &>/dev/null; then
    swww query &>/dev/null || { (setsid swww-daemon &>/dev/null &); sleep 1; }
    swww img "$f"
  elif pidof hyprpaper &>/dev/null; then
    hyprctl -q hyprpaper reload ",$f" 2>/dev/null || { hyprctl -q hyprpaper preload "$f"; hyprctl -q hyprpaper wallpaper ",$f"; }
  elif command -v swaybg &>/dev/null && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    pkill -x swaybg 2>/dev/null; (setsid swaybg -m fill -i "$f" &>/dev/null &)
  elif _e_kde && command -v plasma-apply-wallpaperimage &>/dev/null; then
    plasma-apply-wallpaperimage "$f" >/dev/null && { _t 'Wallpaper set.'; echo; }; return
  elif _e_gnome; then
    gsettings set org.gnome.desktop.background picture-uri "file://$f" || return 1
    gsettings set org.gnome.desktop.background picture-uri-dark "file://$f" 2>/dev/null || true
    _t 'Wallpaper set.'; echo; return 0
  else _t 'Setting the wallpaper needs a wallpaper program. Get one with: e install swww'; echo; return 1; fi
  _t 'Wallpaper set. To keep it after a restart, add it to your config too.'; echo
}

# dark or light mode: KDE color scheme, else the GNOME/GTK setting most apps follow
_e_dark_show() {
  local d=dark s=prefer-dark k=BreezeDark; [[ "$1" == off ]] && { d=light; s=default; k=BreezeLight; }
  if _e_kde && command -v plasma-apply-colorscheme &>/dev/null; then echo "plasma-apply-colorscheme $k"
  elif command -v gsettings &>/dev/null; then echo "gsettings set org.gnome.desktop.interface color-scheme $s"
  else echo "-"; fi
}
_e_dark() {
  local s=prefer-dark k=BreezeDark; [[ "$1" == off ]] && { s=default; k=BreezeLight; }
  if _e_kde && command -v plasma-apply-colorscheme &>/dev/null; then plasma-apply-colorscheme "$k"
  elif command -v gsettings &>/dev/null; then gsettings set org.gnome.desktop.interface color-scheme "$s"
  else _t "This desktop has no dark mode switch e knows. Set it in your desktop's settings."; echo; return 1; fi
}
_e_night_show() {
  if [[ "$1" == off ]]; then
    if command -v hyprsunset &>/dev/null; then echo "pkill hyprsunset"; elif command -v wlsunset &>/dev/null; then echo "pkill wlsunset"
    elif command -v gammastep &>/dev/null; then echo "pkill gammastep"; elif _e_gnome; then echo "gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled false"
    else echo "hyprsunset, wlsunset or gammastep"; fi
  elif _e_hypr && command -v hyprsunset &>/dev/null; then echo "hyprsunset -t 4000"
  elif command -v wlsunset &>/dev/null && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then echo "wlsunset -T 4001 -t 4000"
  elif _e_gnome; then echo "gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled true"
  elif _e_kde; then echo "System Settings → Display → Night Light"
  elif command -v gammastep &>/dev/null; then echo "gammastep -O 4000"
  else echo "hyprsunset, wlsunset or gammastep"; fi
}
# _e_night on|off
_e_night() {
  if [[ "$1" == off ]]; then
    pkill -x hyprsunset 2>/dev/null; pkill -x wlsunset 2>/dev/null; pkill -x gammastep 2>/dev/null
    _e_gnome && gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled false 2>/dev/null
    _t 'Night light is off.'; echo; return 0
  fi
  if _e_hypr && command -v hyprsunset &>/dev/null; then pkill -x hyprsunset 2>/dev/null; (setsid hyprsunset -t 4000 &>/dev/null &)
  elif command -v wlsunset &>/dev/null && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then (setsid wlsunset -T 4001 -t 4000 &>/dev/null &)
  elif _e_gnome && gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled true 2>/dev/null; then :
  elif _e_kde; then _t 'KDE has night light built in: System Settings, then Display, then Night Light.'; echo; return 0
  elif command -v gammastep &>/dev/null; then (setsid gammastep -O 4000 &>/dev/null &)
  else
    if _e_hypr; then _t 'Night light needs hyprsunset. Get it with: e install hyprsunset'
    else _t 'Night light needs gammastep. Get it with: e install gammastep'; fi
    echo; return 1
  fi
  _t 'Night light is on. Turn it off with: e night light off'; echo
}

_e_pick_color() {
  if command -v hyprpicker &>/dev/null; then hyprpicker -a; _t 'Copied the color to the clipboard.'; echo
  else _t 'Picking a color needs hyprpicker. Get it with: e install hyprpicker'; echo; return 1; fi
}

_e_in_wsl() { [[ "${E_OS:-}" == wsl ]] || { [[ -z "${E_OS:-}" ]] && grep -qsi microsoft /proc/sys/kernel/osrelease; }; }
_e_clip_show() {
  if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v wl-copy &>/dev/null; then echo "wl-$1"
  elif _e_in_wsl && command -v clip.exe &>/dev/null; then [[ "$1" == copy ]] && echo "clip.exe" || echo "powershell.exe Get-Clipboard"
  elif command -v xclip &>/dev/null; then [[ "$1" == copy ]] && echo "xclip -selection clipboard" || echo "xclip -selection clipboard -o"
  else echo "wl-$1"; fi
}
# _e_clip copy FILE | paste
_e_clip() {
  if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v wl-copy &>/dev/null; then
    if [[ "$1" == copy ]]; then wl-copy < "$2"; else wl-paste -n 2>/dev/null; echo; fi
  elif [[ -n "${DISPLAY:-}" ]] && command -v xclip &>/dev/null; then
    if [[ "$1" == copy ]]; then xclip -selection clipboard < "$2"; else xclip -selection clipboard -o; echo; fi
  elif _e_in_wsl && command -v clip.exe &>/dev/null; then
    if [[ "$1" == copy ]]; then clip.exe < "$2"; else powershell.exe -NoProfile -Command Get-Clipboard | tr -d '\r'; fi
  else
    _t 'Using the clipboard needs wl-clipboard (Wayland) or xclip (X11). Get it with: e install wl-clipboard'; echo; return 1
  fi
  [[ "$1" == copy ]] && { _t 'Copied %s to the clipboard.' "${2##*/}"; echo; }
  return 0
}

_e_monitors() {
  local line name
  while IFS= read -r line; do
    if [[ "$line" =~ ^Monitor[[:space:]]+([^[:space:]]+) ]]; then name="${BASH_REMATCH[1]}"
    elif [[ "$line" =~ ^[[:space:]]+([0-9]+x[0-9]+)@([0-9]+)(\.([0-9]))? ]]; then
      echo "$name: ${BASH_REMATCH[1]}, $(( BASH_REMATCH[2] + ${BASH_REMATCH[4]:-0} / 5 )) Hz"
    fi
  done < <(hyprctl monitors)
}

# ── packages ─────────────────────────────────────────────────────────────────
# _pkg_more list|count|recent|autoremove: the command for this system
_pkg_more() {
  # an atomic system: what nothing needs anymore is the Flathub apps' leftovers
  if [[ "$1" == autoremove && -n "${E_PKG_ATOMIC:-}" ]]; then
    command -v flatpak &>/dev/null || return 1
    echo "flatpak uninstall --unused -y"; return 0
  fi
  case "$1:${E_PKG_MGR:-}" in
    list:pacman)  echo "pacman -Qe" ;;
    list:apt)     echo "apt-mark showmanual" ;;
    list:dnf|list:zypper) echo "rpm -qa --qf '%{NAME}\n' | sort" ;;
    list:xbps)    echo "xbps-query -m" ;;
    list:apk)     echo "apk info" ;;
    list:nix-env) echo "nix-env -q" ;;
    list:nix)     echo "nix profile list" ;;
    list:brew)    echo "brew leaves" ;;
    count:pacman) echo "pacman -Q | wc -l" ;;
    count:apt)    echo "dpkg-query -f '.\n' -W | wc -l" ;;
    count:dnf|count:zypper) echo "rpm -qa | wc -l" ;;
    count:xbps)   echo "xbps-query -l | wc -l" ;;
    count:apk)    echo "apk info | wc -l" ;;
    count:nix-env) echo "nix-env -q | wc -l" ;;
    count:brew)   echo "brew list | wc -l" ;;
    recent:pacman) echo "grep -E '\\[ALPM\\] (installed|upgraded)' /var/log/pacman.log | tail -15" ;;
    recent:apt)   echo "grep -h ' install ' /var/log/dpkg.log | tail -15" ;;
    recent:dnf|recent:zypper) echo "rpm -qa --last | head -15" ;;
    autoremove:pacman) echo "_pkg_orphans_remove" ;;
    autoremove:apt) echo "sudo apt-get autoremove -y" ;;
    autoremove:dnf) echo "sudo dnf autoremove -y" ;;
    autoremove:zypper) echo "zypper packages --unneeded" ;;
    autoremove:xbps) echo "sudo xbps-remove -Oo" ;;
    autoremove:nix-env|autoremove:nix) echo "nix-collect-garbage -d" ;;
    autoremove:brew) echo "brew autoremove" ;;
    *) return 1 ;;
  esac
}

_pkg_orphans_remove() {
  local -a orph; mapfile -t orph < <(pacman -Qdtq 2>/dev/null)
  if (( ${#orph[@]} == 0 )); then _t 'Nothing to remove.'; echo; return 0; fi
  sudo pacman -Rns --noconfirm "${orph[@]}"
}

# _e_flatpak_id NAME: the Flathub ID of an app that is installed from Flathub
_e_flatpak_id() {
  command -v flatpak &>/dev/null || return 1
  local line al id
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    al="${line%%|*}"; [[ ",$al," == *",$1,"* ]] || continue
    id="${line##*|}"
    [[ "$id" != - ]] && flatpak info "$id" &>/dev/null && { echo "$id"; return 0; }
    return 1
  done <<< "${E_PKG_TABLE:-}"
  return 1
}

# thumbnails and downloaded installers: safe to delete, they come back when needed
_e_cleanup() {
  local t="${XDG_CACHE_HOME:-$HOME/.cache}/thumbnails"
  [[ -d "$t" ]] && { du -sh "$t" 2>/dev/null; rm -rf "${t:?}"/*; }
  local c; c=$(_pkg_clean 2>/dev/null) && [[ -n "$c" ]] && eval "$c"
  _t 'Done.'; echo
}

# ── swap a command whose tool is missing for one that reads /proc ───────────
_e_fallback() {
  local have_ps=0 have_awk=0 old="$CMD"
  # busybox ps (Alpine) has no --sort: count it as missing
  ps -eo pid= --sort=-pid &>/dev/null && have_ps=1
  command -v awk &>/dev/null && have_awk=1
  _FB_SHOW=""
  case "$CMD" in
    "free -h") command -v free &>/dev/null || { CMD="_e_mem"; _FB_SHOW="/proc/meminfo"; } ;;
    uptime*) command -v uptime &>/dev/null || { CMD="_e_uptime"; _FB_SHOW="/proc/uptime"; } ;;
    lscpu*) command -v lscpu &>/dev/null || { CMD="_e_cpu"; _FB_SHOW="/proc/cpuinfo"; } ;;
    who) command -v who &>/dev/null || { CMD="_e_who"; _FB_SHOW="loginctl list-sessions"; } ;;
    *thermal_zone*) CMD="_e_temp"; _FB_SHOW="/sys/class/thermal/*/temp" ;;
    *"/proc/net/fib_trie"*|"ip addr show | grep 'inet ' | awk"*)
      (( have_awk )) && command -v ip &>/dev/null || { CMD="_e_ips"; _FB_SHOW="/proc/net/fib_trie"; } ;;
    "ss -tlnp") command -v ss &>/dev/null || { CMD="_e_ports"; _FB_SHOW="/proc/net/tcp"; } ;;
    "ip -brief address"*) command -v ip &>/dev/null || { CMD="_e_ifaces"; _FB_SHOW="/sys/class/net"; } ;;
    "find "*" -type f 2>/dev/null | wc -l") command -v find &>/dev/null || { CMD="_e_count_files $X_DIR"; _FB_SHOW="bash: $X_DIR/**"; } ;;
    "find "*" -type d -empty"*) command -v find &>/dev/null || { CMD="_e_empty_dirs $X_DIR"; _FB_SHOW="bash: $X_DIR/**/"; } ;;
    ps\ *) if (( ! have_ps )); then
              if [[ "$CMD" == *sort=-%mem* ]]; then CMD="_e_top_proc mem 10"; _FB_SHOW="/proc/*/status"
              else CMD="_e_top_proc cpu 10"; _FB_SHOW="/proc/*/stat"; fi
            fi ;;
    _e_top_apps*) if (( ! have_ps || ! have_awk )); then
                    CMD="_e_top_proc ${CMD#_e_top_apps }"
                    [[ "$CMD" == *mem* ]] && _FB_SHOW="/proc/*/status" || _FB_SHOW="/proc/*/stat"
                  fi ;;
  esac
  # say which program is missing
  if [[ -n "$_FB_SHOW" ]]; then
    local miss; miss=$(_e_missing_tool "$old")
    [[ -n "$miss" ]] && _FB_SHOW+="  ($(_t 'no %s here' "$miss"))"
  fi
  return 0
}

# ── which tool a command needs, and the package that has it ──────────────────
_e_pkg_for() {
  case "$1" in
    free|uptime|ps|top|pkill|pgrep|kill|watch|vmstat|w) echo procps ;;
    who|whoami|nproc|df|du|ls|sort|head|tail|wc|cat|date) echo coreutils ;;
    lscpu|lsblk|findmnt|cal|rfkill|dmesg|mount) echo util-linux ;;
    awk) echo gawk ;;
    find|xargs) echo findutils ;;
    ip|ss) echo iproute2 ;;
    ping|tracepath) echo iputils ;;
    nmcli) echo networkmanager ;;
    lspci) echo pciutils ;;
    lsusb) echo usbutils ;;
    smartctl) echo smartmontools ;;
    sensors) echo lm_sensors ;;
    bluetoothctl) echo bluez ;;
    *) echo "$1" ;;
  esac
}

# the first program in a command line that isn't installed (empty if all are)
_e_missing_tool() {
  local seg w
  local -a parts
  IFS=$'\n' read -r -d '' -a parts < <(printf '%s' "$1" | tr '|;&' '\n\n\n'; printf '\0')
  for seg in "${parts[@]}"; do
    read -r w _ <<< "$seg"
    [[ "$w" == sudo ]] && { seg="${seg#*sudo }"; read -r w _ <<< "$seg"; }
    [[ -z "$w" || "$w" == *=* || "$w" == [\(\{\!.] || "$w" == "then" || "$w" == "else" || "$w" == "fi" ]] && continue
    type -t "$w" &>/dev/null || { echo "$w"; return; }
  done
}

# ── the requests ─────────────────────────────────────────────────────────────
_X() { X_WHY="$1"; X_A1="${2:-}"; X_A2="${3:-}"; }

# _ev_secs N UNIT → seconds
# ── screen recording ─────────────────────────────────────────────────────────
# which recorder this desktop can use: wf (wlroots Wayland), x11, gdi (Windows)
_e_rec_tool() {
  if declare -f _e_on_windows &>/dev/null && _e_on_windows; then command -v ffmpeg &>/dev/null && echo gdi && return 0; return 1; fi
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then command -v wf-recorder &>/dev/null && echo wf && return 0; return 1; fi
  [[ -n "${DISPLAY:-}" ]] && command -v ffmpeg &>/dev/null && echo x11 && return 0
  return 1
}
# shellcheck disable=SC2088  # shown to people, not expanded
_e_rec_show() {
  local secs="$1" f='~/Videos/Recording-….mp4'
  case "$(_e_rec_tool)" in
    wf)  if [[ -n "$secs" ]]; then echo "timeout -s INT $secs wf-recorder -f $f"; else echo "wf-recorder -f $f  (Ctrl+C stops it)"; fi ;;
    x11) echo "ffmpeg -f x11grab -i ${DISPLAY:-:0}${secs:+ -t $secs} $f" ;;
    gdi) echo "ffmpeg -f gdigrab -i desktop${secs:+ -t $secs} $f" ;;
    *)   echo "wf-recorder or ffmpeg" ;;
  esac
}
_e_record() {
  local secs="${1:-}" tool f
  if ! tool=$(_e_rec_tool); then
    if declare -f _e_on_windows &>/dev/null && _e_on_windows; then _t 'Recording the screen needs ffmpeg. Get it with: e install ffmpeg'
    elif [[ -n "${WAYLAND_DISPLAY:-}" ]] && _e_gnome; then _t 'GNOME records the screen itself: press Ctrl+Shift+Alt+R to start and stop.'
    elif [[ -n "${WAYLAND_DISPLAY:-}" ]] && _e_kde; then _t 'On KDE, Spectacle records the screen: open it and pick Record.'
    elif [[ -n "${WAYLAND_DISPLAY:-}" ]]; then _t 'Recording the screen needs wf-recorder. Get it with: e install wf-recorder'
    else _t 'Recording the screen needs ffmpeg. Get it with: e install ffmpeg'; fi
    echo; return 1
  fi
  mkdir -p "$HOME/Videos"; f="$HOME/Videos/Recording-$(date +%Y-%m-%d-%H%M%S).mp4"
  if [[ -n "$secs" ]]; then _t 'Recording for %s. Press Ctrl+C to stop early.' "$(_e_dur "$secs")"; else _t 'Recording. Press Ctrl+C to stop.'; fi; echo
  # Ctrl+C stops the recorder, which finishes the file; e carries on to say where it is
  trap ':' INT
  case "$tool" in
    wf)  if [[ -n "$secs" ]]; then timeout -s INT "$secs" wf-recorder -f "$f" >/dev/null 2>&1; else wf-recorder -f "$f" >/dev/null 2>&1; fi ;;
    x11) ffmpeg -loglevel error -nostdin -f x11grab -i "${DISPLAY:-:0}" ${secs:+-t "$secs"} -pix_fmt yuv420p "$f" ;;
    gdi) MSYS_NO_PATHCONV=1 ffmpeg -loglevel error -nostdin -f gdigrab -i desktop ${secs:+-t "$secs"} -pix_fmt yuv420p "$(declare -f _winpath &>/dev/null && _winpath "$f" || echo "$f")" ;;
  esac
  trap - INT
  if [[ -s "$f" ]]; then _t 'Saved to %s' "$f"; echo; else _t "The recording didn't start."; echo; return 1; fi
}
# 90 -> "1 min 30 s", 60 -> "1 min"
_e_dur() {
  local s="$1" out=""
  (( s >= 3600 )) && { out="$(( s / 3600 )) h"; s=$(( s % 3600 )); }
  (( s >= 60 )) && { out+="${out:+ }$(( s / 60 )) min"; s=$(( s % 60 )); }
  (( s > 0 )) && out+="${out:+ }$s s"
  echo "${out:-0 s}"
}

_ev_secs() {
  case "$2" in
    s|sec|secs|second|seconds) echo "$1" ;;
    h|hr|hrs|hour|hours) echo $(( $1 * 3600 )) ;;
    *) echo $(( $1 * 60 )) ;;
  esac
}

_everyday() {
  local i="$I" m loc w vmn
  local S='[[:space:]]+' O='[[:space:]]*'
  X_SHOW=""; X_DIR="."
  local U='(usb|usb[[:space:]]+(drive|stick|key)|flash[[:space:]]+drive|thumb[[:space:]]+drive|pen[[:space:]]*drive|stick|[uU][[:space:]]*盘|优盘|/dev/[a-z0-9]+)'
  local VM='(vm|virtual[[:space:]]+machine|qemu)'
  # run an ISO in a virtual machine (lib/vm.sh). The words are matched in
  # lowercase; the file name is taken as it was typed, from the same place.
  if [[ "$i" =~ ^((run|boot|start|open|try|test)${S}(the${S})?(iso${S}|image${S})?)(.+\.iso)${S}(in|on|inside|with)${S}(an?${S}|the${S}|my${S})?${VM}$ ]]; then
    _e_vm_lib; _ev_vm "${INPUT:${#BASH_REMATCH[1]}:${#BASH_REMATCH[5]}}"
  elif [[ "$i" =~ ^((run|boot|start|open|try)${S}(it${S})?(in|on|inside|with)${S}(an?${S}|the${S}|my${S})?${VM}${S})(.+\.iso)$ ]]; then
    _e_vm_lib; _ev_vm "${INPUT:${#BASH_REMATCH[1]}:${#BASH_REMATCH[7]}}"
  elif [[ "$i" =~ ^((make|create)${S}(an?${S})?${VM}${S}(from|with|for|of|out${S}of)${S})(.+\.iso)$ ]]; then
    _e_vm_lib; _ev_vm "${INPUT:${#BASH_REMATCH[1]}:${#BASH_REMATCH[6]}}"
  # try an ISO: a VM or a USB stick
  elif [[ "$i" =~ ^((try|open|install|boot)${S}(the${S}|this${S})?(iso${S}|image${S})?)(.+\.iso)$ ]]; then
    _e_vm_lib; _ev_try "${INPUT:${#BASH_REMATCH[1]}:${#BASH_REMATCH[5]}}"
  elif [[ "$i" =~ ^try(${S}(an?|the|my|this))?(${S}(linux${S})?(iso|distro))?$ ]]; then
    _e_vm_lib; _ev_try ""
  # start or delete a VM by (part of) its name
  elif [[ "$i" =~ ^(start|boot|run|open|launch)${S}(up${S})?(the${S}|my${S}|a${S})?((.+)${S})?(vm|virtual${S}machine)$ ]]; then
    _e_vm_lib; _ev_vm_start "${BASH_REMATCH[5]}"
  elif [[ "$i" =~ ^(delete|remove|erase)${S}(the${S}|my${S})?((.+)${S})?(vm|virtual${S}machine)$ ]]; then
    _e_vm_lib; _ev_vm_delete "${BASH_REMATCH[4]}"
  # the name after "vm" (Spanish, French, Russian, Chinese and Arabic say it so),
  # only when a VM has that name: "open virtual machine manager" is an app
  elif [[ "$i" =~ ^((start|boot|run|open|launch)${S}(up${S})?(the${S}|my${S}|a${S})?(vm|virtual${S}machine)${S}((called|named)${S})?)(.+\.iso)$ ]]; then
    _e_vm_lib; _ev_vm "${INPUT:${#BASH_REMATCH[1]}:${#BASH_REMATCH[8]}}"
  elif [[ "$i" =~ ^(start|boot|run|open|launch)${S}(up${S})?(the${S}|my${S}|a${S})?(vm|virtual${S}machine)${S}((called|named)${S})?(.+)$ ]] &&
       vmn="${BASH_REMATCH[7]}" && _e_vm_lib && _e_vm_has "$vmn"; then
    _ev_vm_start "$vmn"
  elif [[ "$i" =~ ^(delete|remove|erase)${S}(the${S}|my${S})?(vm|virtual${S}machine)${S}((called|named)${S})?(.+)$ ]] &&
       vmn="${BASH_REMATCH[6]}" && _e_vm_lib && _e_vm_has "$vmn"; then
    _ev_vm_delete "$vmn"
  # burn an ISO to a USB drive
  elif [[ "$INPUT" =~ ^(burn|flash|write|put|copy|image)${S}(the${S})?(iso${S}|image${S})?(.+\.(iso|img))(${S}(to|on|onto|in|into))?${S}(a${S}|the${S}|my${S})?${U}$ ]]; then
    m="${BASH_REMATCH[9]}"; [[ "$m" == /dev/* ]] || m=usb
    _ev_burn "${BASH_REMATCH[4]}" "$m"
  elif [[ "$INPUT" =~ ^(burn|flash)${S}(the${S})?(iso${S}|image${S})?([^[:space:]]+\.(iso|img))$ ]]; then
    _ev_burn "${BASH_REMATCH[4]}" usb
  elif [[ "$i" =~ ^(burn|flash|write)(${S}(an?|the|my))?(${S}(iso|image|linux${S}iso))?(${S}(to|on|onto)(${S}(a|the|my))?${S}${U})?$|^(make|create)${S}(a${S})?(bootable${S})(usb|usb${S}drive|usb${S}stick|flash${S}drive)$ ]]; then
    _ev_burn "" usb
  elif [[ "$INPUT" =~ ^(make|create)${S}(a${S})?(bootable${S})?(usb|usb${S}drive|usb${S}stick|flash${S}drive)${S}(from|with|out${S}of|for)${S}(.+\.(iso|img))$ ]]; then
    _ev_burn "${BASH_REMATCH[6]}" usb
  # ports
  elif [[ "$i" =~ (listening|open)${S}(on${S})?ports?|ports?${S}(are${S})?(open|listening)|^(which|what)${S}ports ]]; then
    CMD="ss -tlnp"; INTENT="network"
  # Wi-Fi
  elif [[ "$i" =~ wi-?fi${S}password|password${S}(for|of)${S}(the${S}|my${S})?wi-?fi ]]; then
    CMD="nmcli device wifi show-password"; INTENT="x"; _X 'Shows the name and password of the Wi-Fi you are connected to.'
  elif [[ "$INPUT" =~ ^connect${S}(to${S})?(the${S})?(wi-?fi|network|wireless)(${S}network)?(${S}(called|named))?${S}(.+)$ ]]; then
    m="${BASH_REMATCH[7]}"
    CMD="nmcli --ask device wifi connect $(_q "$m")"; INTENT="x"; _X 'Connects to the Wi-Fi network %s. It asks for the password if it needs one.' "$m"
  elif [[ "$i" =~ ^connect${S}to${S}(the${S})?(wi-?fi|internet|a${S}network)$ ]]; then
    CMD="nmcli device wifi list"; INTENT="x"; _X 'Lists Wi-Fi networks in range. Connect with: e connect to wifi NAME'
  elif [[ "$i" =~ ^(turn|switch)${S}(on|off)${S}(the${S})?wi-?fi$|^(turn|switch)${S}(the${S})?wi-?fi${S}(on|off)$|^(enable|disable|close|open)${S}(the${S})?wi-?fi$ ]]; then
    [[ "$i" == *" on"* || "$i" =~ ^(enable|open) ]] && m=on || m=off
    CMD="nmcli radio wifi $m"; INTENT="x"
    [[ $m == on ]] && _X 'Turns Wi-Fi on.' || _X 'Turns Wi-Fi off.'
  # "reconnect wifi", "turn the wifi off and on again"
  elif [[ "$i" =~ ^reconnect(${S}to)?(${S}the|${S}my)?${S}wi-?fi$|^(turn|switch)${S}(the${S}|my${S})?wi-?fi${S}off${S}and${S}(back${S})?on(${S}again)?$|^(turn|switch)${S}off${S}and${S}(back${S})?on${S}(the${S}|my${S})?wi-?fi$ ]]; then
    CMD="nmcli radio wifi off && sleep 2 && nmcli radio wifi on"; INTENT="x"; _X 'Turns Wi-Fi off and on again.'
  elif [[ "$i" =~ ^(turn|switch)${S}(on|off)${S}(the${S})?bluetooth$|^(turn|switch)${S}(the${S})?bluetooth${S}(on|off)$|^(enable|disable|close|open)${S}(the${S})?bluetooth$ ]]; then
    [[ "$i" == *" on"* || "$i" =~ ^(enable|open) ]] && m=on || m=off
    if [[ $m == on ]]; then CMD="bluetoothctl power on 2>/dev/null || rfkill unblock bluetooth"; _X 'Turns Bluetooth on.'
    else CMD="bluetoothctl power off 2>/dev/null || rfkill block bluetooth"; _X 'Turns Bluetooth off.'; fi
    INTENT="x"
  # who and where
  elif [[ "$i" =~ ^(who${S}am${S}i|whoami|what.?s${S}my${S}(user${O}name|login))$ ]]; then
    CMD="id -un"; INTENT="x"; _X 'Shows your username.'
  elif [[ "$i" =~ ^(change|set|rename)${S}(my${S}|the${S})?(host${O}name|computer${S}name|computer.?s${S}name)(${S}to)?${S}([a-z0-9][a-z0-9-]*)$ ]]; then
    m="${BASH_REMATCH[5]}"
    CMD="sudo hostnamectl set-hostname $(_q "$m")"; INTENT="x-config"; IS_DESTRUCTIVE=true; _X 'Changes the name of this computer to %s.' "$m"
  elif [[ "$i" =~ (host${O}name|computer${S}name|computer.?s${S}name|name${S}of${S}(this|my)${S}computer) ]]; then
    CMD="cat /proc/sys/kernel/hostname"; INTENT="x"; _X 'Shows the name of this computer on the network.'
  # hardware
  elif [[ "$i" =~ how${S}many${S}(cpu${S}|processor${S})?(cores|threads|cpus|processors) ]]; then
    CMD="_e_cores"; X_SHOW="nproc"; INTENT="x"; _X 'Counts the processor cores.'
  elif [[ "$i" =~ ^(what|which)${S}(cpu|processor)|^(what.?s${S})?my${S}(cpu|processor)$ ]]; then
    CMD="_e_cpu"; X_SHOW="lscpu"; INTENT="x"; _X 'Shows processor details.'
  elif [[ "$i" =~ (gpu|graphics${S}card|video${S}card|graphics${S}chip) ]]; then
    CMD="_e_gpu"; X_SHOW="lspci | grep -i vga"; INTENT="x"; _X 'Shows your graphics card.'
  elif [[ "$i" =~ (disk|drive|ssd|hdd|hard${S}drive)s?${S}health|^check${S}(my${S}|the${S})?(disk|drive|ssd)s?$|(disk|drive|ssd)${S}(is${S})?(dying|failing|healthy|ok)$ ]]; then
    CMD="_e_disk_health"; X_SHOW="smartctl -H"; INTENT="x"; _X 'Asks each disk whether it is healthy (SMART).'
  elif [[ "$i" =~ (is${S}my${S}|my${S})(disk|drive|storage)${S}(is${S})?full|disk${S}full ]]; then
    CMD="$DISK_CMD"; INTENT="disk"
  elif [[ "$i" =~ (mounted|plugged${S}in)${S}(drives|disks|partitions)|^(show|list)${S}(my${S}|the${S})?(drives|mounts|mount${S}points)$ ]]; then
    CMD="lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,LABEL 2>/dev/null || df -h"; INTENT="disk"
  elif [[ "$i" =~ usb${S}(devices|drives|things|stuff)|what.?s${S}plugged${S}in|^lsusb$ ]]; then
    CMD="_e_usb"; X_SHOW="lsusb"; INTENT="x"; _X 'Lists the USB devices plugged in.'
  elif [[ "$i" =~ pci${S}devices|^lspci$|what${S}hardware ]]; then
    CMD="lspci"; INTENT="x"; _X 'Lists the hardware inside this computer (PCI devices).'
  elif [[ "$i" =~ (what|which)${S}(desktop|de|desktop${S}environment|window${S}manager|wm)(${S}am${S}i|${S}is${S}this|${S}do${S}i)? ]]; then
    CMD='echo "${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-?}} (${XDG_SESSION_TYPE:-?})"'; INTENT="x"
    _X 'Shows which desktop you are using, and whether it runs on Wayland or X11.'
  elif [[ "$i" =~ (what|which)${S}shell ]]; then
    CMD='echo "${SHELL:-?}"'; INTENT="x"; _X 'Shows your login shell.'
  elif [[ "$i" =~ (screen|display|monitor)${S}(resolution|size)|^(what.?s${S})?(my${S}|the${S})?resolution ]]; then
    CMD="_e_resolution"; X_SHOW="/sys/class/drm/*/modes"; _e_hypr && X_SHOW="hyprctl monitors"; INTENT="x"; _X 'Shows the resolution of each screen.'
  # window commands
  elif [[ "$i" =~ (^|${S})full${O}screen($|${S}) && ! "$i" =~ ^(what|how|why|is|does|can) ]] && _ev_win fullscreen "$i"; then :
  elif [[ "$i" =~ (^|${S})maximi[sz]ed?($|${S}) && ! "$i" =~ ^(what|how|why|is|does|can) ]] && _ev_win maximize "$i"; then :
  elif [[ "$i" =~ ^((make|let|toggle)${S})?(this${S}|the${S}|my${S})?([^[:space:]]+${S})?(window${S})?(float|floating|unfloat|tile|tiled)$|^(float|unfloat|tile)${S}(this${S}|the${S}|my${S})?[^[:space:]]+(${S}window)?$|^(toggle${S})?floating$ ]] && _ev_win float "$i"; then :
  elif [[ "$i" =~ ^pin(${S}(this|the|my))?(${S}[^[:space:]]+)?(${S}window)?$|^(keep|make|put)${S}(this${S}|the${S}|my${S})?([^[:space:]]+${S})?(window${S})?(always${S})?on${S}top$ ]] && _ev_win pin "$i"; then :
  elif [[ "$i" =~ ^(center|centre)(${S}(this|the|my))?(${S}[^[:space:]]+)?(${S}window)?$|^move${S}(this${S}|the${S})?window${S}to${S}the${S}(center|centre|middle)$ ]] && _ev_win center "$i"; then :
  elif [[ "$i" =~ ^move${S}(this${S}|the${S}|my${S})?window${S}(to${S}the${S}|one${S}spot${S})?(left|right|up|down)$ ]] && _ev_win "${BASH_REMATCH[3]}" "$i"; then :
  elif [[ "$i" =~ ^(move|send|put)${S}([a-z0-9._-]+)(${S}window)?${S}to${S}workspace${S}([0-9]{1,2})$ ]] && w="${BASH_REMATCH[2]}" m="${BASH_REMATCH[4]}" \
       && [[ ! "$w" =~ ^(this|the|my|window|terminal|app)$ ]] && _ev_win "ws:$m" "$i"; then :
  elif [[ "$i" =~ ^(focus|switch${S}to|go${S}to|bring${S}up|show(${S}me)?)${S}(the${S}|my${S})?([a-z0-9._-]+)(${S}window)?$ ]] && _ev_win focus "$i"; then :
  elif [[ "$i" =~ ^close${S}(the${S}|my${S})?([a-z0-9._-]+)${S}window$ ]] && _ev_win close "$i"; then :
  # Hyprland, Sway and other Wayland desktops
  elif [[ "$i" =~ ^((go|switch)${S}to${S}|show${S}(me${S})?|open${S}|go${S}|move${S})?workspace${S}([0-9]{1,2})(-[^[:space:]]+|${S}@to)?$ ]]; then
    m="${BASH_REMATCH[4]}"
    CMD="_e_workspace workspace $m"; INTENT="x"; _X 'Switches to workspace %s.' "$m"
    if _e_sway && ! _e_hypr; then X_SHOW="swaymsg workspace number $m"; else X_SHOW="hyprctl dispatch workspace $m"; fi
  elif [[ "$i" =~ ^(move|send|put)${S}(this${S}|the${S}|my${S})?(window|terminal|app)${S}to${S}workspace${S}([0-9]{1,2})$ ]]; then
    m="${BASH_REMATCH[4]}"
    CMD="_e_workspace movetoworkspace $m"; INTENT="x"; _X 'Moves this window to workspace %s.' "$m"
    if _e_sway && ! _e_hypr; then X_SHOW="swaymsg move container to workspace number $m"; else X_SHOW="hyprctl dispatch movetoworkspace $m"; fi
  elif [[ "$i" =~ ^(list|show)(${S}me)?(${S}(all|my|the))?(${S}open)?${S}windows$|^what${S}windows${S}(are${S})?open$|^(which|what)${S}(apps|programs)${S}are${S}open$ ]]; then
    CMD="_e_windows"; INTENT="x"
    if _e_sway && ! _e_hypr; then X_SHOW="swaymsg -t get_tree"; _X 'Lists the apps that have windows open.'
    else X_SHOW="hyprctl clients"; _X 'Lists the open windows and the workspace each one is on.'; fi
  elif [[ "$i" =~ ^(show|list)(${S}me)?(${S}(all|my|the))?${S}(keybinds|keybindings|key${S}bindings|shortcuts|keyboard${S}shortcuts|hotkeys|binds)$|^what${S}are${S}(my|the)${S}(keybinds|keybindings|shortcuts|keyboard${S}shortcuts|hotkeys)$ ]]; then
    CMD="_e_binds"; INTENT="x"; _X 'Lists your keyboard shortcuts.'
    if _e_sway && ! _e_hypr; then X_SHOW="grep bindsym ~/.config/sway/config"; else X_SHOW="hyprctl binds"; fi
  elif [[ "$i" =~ ^(reload|refresh|restart)${S}(hyprland|hypr|sway|my${S}(hyprland${S}|sway${S})?config|the${S}config)$ ]]; then
    INTENT="x"; _X 'Reloads your desktop config, so your changes take effect.'
    if [[ "$i" == *sway* ]] || { _e_sway && ! _e_hypr; }; then CMD="swaymsg reload"; else CMD="hyprctl reload"; fi
  elif [[ "$i" =~ ^((start${S}(a${S})?)?screen${O}record(ing)?|record${S}(my${S}|the${S})?(screen|desktop)|start${S}recording${S}(my${S}|the${S})?screen)(${S}(for${S})?([0-9]+)${O}(s|sec|secs|seconds?|m|min|mins|minutes?|h|hr|hrs|hours?))?$ ]]; then
    local n="${BASH_REMATCH[10]:-}" u="${BASH_REMATCH[11]:-}" secs=""
    [[ -n "$n" ]] && secs=$(_ev_secs "$n" "$u")
    [[ -n "$secs" ]] && (( secs > 14400 )) && secs=14400
    CMD="_e_record $secs"; X_SHOW=$(_e_rec_show "$secs"); INTENT="x"
    if [[ -n "$secs" ]]; then _X 'Records the screen for %s and saves it in %s.' "$(_e_dur "$secs")" "$(_human_path "$HOME/Videos")"
    else _X 'Records the screen until you press Ctrl+C, and saves it in %s.' "$(_human_path "$HOME/Videos")"; fi
  elif [[ "$i" =~ ^(take${S}(a${S})?|grab${S}(a${S})?)?screen${O}shot${S}(of${S})?(an${S}|a${S}|the${S})?(area|region|selection|part(${S}of${S}(the${S})?screen)?)$|^(screenshot|capture)${S}(an${S}|a${S})?(area|region|selection)$ ]]; then
    CMD="_e_shot area"; X_SHOW=$(_e_shot_show area); INTENT="x"
    _X 'You drag over part of the screen, and it saves a screenshot of that part in %s.' "$(_human_path "${XDG_PICTURES_DIR:-$HOME/Pictures}")"
  elif [[ "$i" =~ ^(copy${S}(a${S})?screen${O}shot(${S}to${S}(the${S})?clipboard)?|screen${O}shot${S}to${S}(the${S})?clipboard)$ ]]; then
    CMD="_e_shot clip"; X_SHOW=$(_e_shot_show clip); INTENT="x"; _X 'Takes a screenshot and copies it, ready to paste.'
  elif [[ "$INPUT" =~ ^(set|change|make)${S}(my${S}|the${S})?(wallpaper|background|desktop${S}background)${S}(to|as)${S}(.+)$ || "$INPUT" =~ ^(set|use|make)${S}(.+\.(jpe?g|png|webp|gif))${S}(as${S}(my${S}|the${S})?)?(wallpaper|background)$ || "$INPUT" =~ ^()(.+\.(jpe?g|png|webp|gif))${S}set${S}as${S}(my${S}|the${S})?(wallpaper|background)$ ]]; then
    if [[ "$INPUT" =~ ^(set|change|make)${S}(my${S}|the${S})?(wallpaper|background|desktop${S}background)${S}(to|as)${S}(.+)$ ]]; then w="${BASH_REMATCH[5]}"
    else [[ "$INPUT" =~ ^(set${S}|use${S}|make${S})?(.+\.(jpe?g|png|webp|gif))${S} ]]; w="${BASH_REMATCH[2]}"; fi
    w=$(_path "$w"); [[ "$w" == /* ]] || w="$PWD/$w"
    CMD="_e_wallpaper $(_q "$w")"; X_SHOW=$(_e_wallpaper_show "$(_q "$w")"); INTENT="x"; _X 'Sets %s as your wallpaper.' "${w##*/}"
  elif [[ "$i" =~ ^((turn|switch)${S}(on|off)${S}(the${S})?(night${S}light|night${S}mode|night${S}shift|blue${O}light${S}filter)|(night${S}light|night${S}mode|night${S}shift|blue${O}light${S}filter)(${S}(on|off))?|(enable|disable|start|stop)${S}(the${S})?(night${S}light|night${S}mode|night${S}shift|blue${O}light${S}filter))$ ]]; then
    if [[ "$i" =~ (^|${S})(off|disable|stop)($|${S}) ]]; then CMD="_e_night off"; X_SHOW=$(_e_night_show off); _X 'Turns night light off.'
    else CMD="_e_night on"; X_SHOW=$(_e_night_show on); _X 'Makes the screen warmer, easier on the eyes at night.'; fi
    INTENT="x"
  elif [[ "$i" =~ ^(turn${S}(on|off)|enable|disable|switch${S}to|use|go)${S}(the${S})?(dark|light)${S}(mode|theme)$|^(dark|light)${S}(mode|theme)(${S}(on|off))?$ ]]; then
    local d=on; [[ "$i" =~ light ]] && d=off; [[ "$i" =~ (^|${S})(off|disable)($|${S}) ]] && { [[ "$d" == on ]] && d=off || d=on; }
    CMD="_e_dark $d"; X_SHOW=$(_e_dark_show "$d"); INTENT="x"
    if [[ "$d" == on ]]; then _X 'Switches to dark mode.'; else _X 'Switches to light mode.'; fi
  elif [[ "$i" =~ ^(pick|grab|get)${S}(a${S})?colou?r(${S}from${S}(the${S})?screen)?$|^colou?r${S}picker$ ]]; then
    CMD="_e_pick_color"; X_SHOW="hyprpicker -a"; INTENT="x"; _X 'Click anywhere on the screen, and the color is copied as a hex code.'
  elif [[ "$INPUT" =~ ^copy${S}(the${S}(text|contents)${S}(of|in)${S})?(.+)${S}to${S}(the${S}|my${S})?clipboard$ ]]; then
    w=$(_path "${BASH_REMATCH[4]}")
    [[ -f "$w" ]] || return 1
    CMD="_e_clip copy $(_q "$w")"; X_SHOW="$(_e_clip_show copy) < $(_q "$w")"; INTENT="x"; _X 'Copies the text in %s, ready to paste.' "${w##*/}"
  elif [[ "$i" =~ ^(what.?s|show(${S}me)?|paste)${S}(in${S})?(on${S})?(my${S}|the${S})?clipboard$ ]]; then
    CMD="_e_clip paste"; X_SHOW=$(_e_clip_show paste); INTENT="x"; _X 'Shows what you last copied.'
  # screen, sound
  elif [[ "$i" =~ ^(take${S}(a${S})?|grab${S}(a${S})?|make${S}a${S}|get${S}(a${S})?|(i${S})?(need|want)${S}a${S})?screen${O}shot$|^(capture|take${S}a${S}picture${S}of)${S}(my${S}|the${S})?screen$ ]]; then
    CMD="_e_screenshot"; X_SHOW=$(_e_tool_show screenshot); INTENT="x"
    _X 'Takes a screenshot and saves it in %s.' "$(_human_path "${XDG_PICTURES_DIR:-$HOME/Pictures}")"
  elif [[ "$i" =~ ^(un)?mute(${S}(the${S}|my${S})?(sound|volume|audio|speakers?|computer))?$ ]]; then
    if [[ -n "${BASH_REMATCH[1]}" ]]; then CMD="_e_volume unmute"; _X 'Unmutes the sound.'; else CMD="_e_volume mute"; _X 'Mutes the sound.'; fi
    X_SHOW=$(_e_tool_show volume "${CMD#_e_volume }"); INTENT="x"
  elif [[ "$i" =~ (volume|sound)(${S}to)?${S}([0-9]{1,3})${O}(%|percent)?$ ]]; then
    m="${BASH_REMATCH[3]}"; (( m > 100 )) && m=100
    CMD="_e_volume set $m"; X_SHOW=$(_e_tool_show volume set "$m"); INTENT="x"; _X 'Sets the volume to %s.' "$m%"
  elif [[ "$i" =~ ^((turn|crank)${S}(the${S})?(volume|sound|it)${S}up|(raise|increase|louder)(${S}the)?(${S}(volume|sound))?|(volume|sound)${S}up|make${S}it${S}louder|louder)$ ]]; then
    CMD="_e_volume up"; X_SHOW=$(_e_tool_show volume up); INTENT="x"; _X 'Turns the volume up.'
  elif [[ "$i" =~ ^((turn)${S}(the${S})?(volume|sound|it)${S}down|(lower|decrease|reduce|quieter)(${S}the)?(${S}(volume|sound))?|(volume|sound)${S}down|make${S}it${S}quieter|quieter)$ ]]; then
    CMD="_e_volume down"; X_SHOW=$(_e_tool_show volume down); INTENT="x"; _X 'Turns the volume down.'
  elif [[ "$i" =~ brightness(${S}to)?${S}([0-9]{1,3})${O}(%|percent)?$ ]]; then
    m="${BASH_REMATCH[2]}"; (( m > 100 )) && m=100
    CMD="_e_brightness set $m"; X_SHOW=$(_e_tool_show brightness set "$m"); INTENT="x"; _X 'Sets the screen brightness to %s.' "$m%"
  elif [[ "$i" =~ ^((increase|raise|turn${S}up)(${S}the)?${S}brightness|brightness${S}up|(make${S}(the${S})?screen${S})?brighter)$ ]]; then
    CMD="_e_brightness up"; X_SHOW=$(_e_tool_show brightness up); INTENT="x"; _X 'Makes the screen brighter.'
  elif [[ "$i" =~ ^((decrease|lower|reduce|turn${S}down|dim)(${S}the)?${S}(brightness|screen)|brightness${S}down|(make${S}(the${S})?screen${S})?(dimmer|darker))$ ]]; then
    CMD="_e_brightness down"; X_SHOW=$(_e_tool_show brightness down); INTENT="x"; _X 'Makes the screen dimmer.'
  # power
  elif [[ "$i" =~ ^(log${O}out|sign${O}out|log${S}me${S}out|sign${S}me${S}out)$ ]]; then
    if _e_hypr; then CMD="hyprctl dispatch exit"; elif _e_sway; then CMD="swaymsg exit"; else CMD='loginctl terminate-session "${XDG_SESSION_ID:-}"'; fi
    INTENT="x-power"; IS_DESTRUCTIVE=true; _X 'Logs you out. Save your work first.'
  elif [[ "$i" =~ ^hibernate(${S}(the${S}|my${S})?(computer|pc|laptop))?$ ]]; then
    CMD="systemctl hibernate"; INTENT="x-power"; IS_DESTRUCTIVE=true
    _X 'Saves everything to disk and turns the computer off. It comes back where you left off.'
  elif [[ "$i" =~ ^(shut${O}down|power${S}off|turn${S}off|reboot|restart)(${S}(the|my|this)${S}(computer|pc|laptop|system))?${S}at${S}([0-9]{1,2})(:([0-9]{2}))?${O}(am|pm)?$ ]]; then
    local hh="${BASH_REMATCH[5]}" mm="${BASH_REMATCH[7]:-00}" ap="${BASH_REMATCH[8]}"
    hh=$(( 10#$hh ))
    [[ "$ap" == pm && $hh -lt 12 ]] && hh=$(( hh + 12 )); [[ "$ap" == am && $hh -eq 12 ]] && hh=0
    if (( hh > 23 || 10#$mm > 59 )); then return 1; fi
    m=$(printf '%02d:%s' "$hh" "$mm")
    if [[ "$i" =~ ^(reboot|restart) ]]; then CMD="sudo shutdown -r $m"; _X 'Restarts the computer at %s. Undo with: e cancel shutdown' "$m"
    else CMD="sudo shutdown $m"; _X 'Turns the computer off at %s. Undo with: e cancel shutdown' "$m"; fi
    INTENT="x-power"; IS_DESTRUCTIVE=true
  # versions
  elif [[ "$i" =~ ^(what${S}|which${S})?(version${S}of|which${S}version${S}of)${S}([a-z0-9._+-]+)(${S}(do${S}i${S}have|is${S}installed|is${S}this|am${S}i${S}(on|running)))?$ || "$i" =~ ^what${S}version${S}of${S}([a-z0-9._+-]+)${S}(do${S}i${S}have|is${S}installed)$ || "$i" =~ ^([a-z0-9._+-]+)${S}version$ ]]; then
    w="${BASH_REMATCH[3]:-${BASH_REMATCH[1]}}"
    [[ "$i" =~ ^([a-z0-9._+-]+)${S}version$ ]] && w="${BASH_REMATCH[1]}"
    case "$w" in os|linux|kernel|system|distro|e|ultra|my|the|which|what) return 1 ;; esac
    [[ "$w" == python ]] && { command -v python3 &>/dev/null || ! command -v python &>/dev/null; } && w=python3
    CMD="$(_q "$w") --version 2>&1 | head -2"
    [[ "$w" == hyprland ]] && CMD="hyprctl version | head -1"
    INTENT="x"; _X 'Shows which version of %s you have.' "$w"
  # packages
  elif [[ "$i" =~ ^(list|show)(${S}(all|me))?(${S}(my|the))?${S}installed${S}(packages|apps|programs|software)$|what${S}(packages|apps|programs|software)${S}(are${S}installed|do${S}i${S}have(${S}installed)?)$|^installed${S}packages$ ||
          "$i" =~ ^(list|show)(${S}me)?(${S}all)?(${S}(my|the))?${S}(apps|programs|applications|software)$ ]]; then
    CMD=$(_pkg_more list) || return 1; INTENT="x"; _X 'Lists the packages you installed.'
  elif [[ "$i" =~ how${S}many${S}(packages|apps|programs)(${S}(are|do${S}i${S}have))?(${S}installed)?$ ]]; then
    CMD=$(_pkg_more count) || return 1; INTENT="x"; _X 'Counts the installed packages.'
  elif [[ "$i" =~ what${S}did${S}i${S}(just${S})?install|recently${S}installed|installed${S}recently|last${S}installed ]]; then
    CMD=$(_pkg_more recent) || return 1; INTENT="x"; _X 'Shows the packages installed most recently.'
  elif [[ "$i" =~ (remove|clean${O}up|delete|get${S}rid${S}of|uninstall)${S}(the${S}|all${S})?(old|unused|unneeded|orphan(ed)?|leftover)${S}(packages|dependencies|deps|apps)|^autoremove$ ]]; then
    CMD=$(_pkg_more autoremove) || return 1; INTENT="x-install"; IS_DESTRUCTIVE=true; _X 'Removes packages that nothing needs anymore.'
  elif [[ "$i" =~ ^(free${S}up${S}(some${S})?(disk${S})?space|(clear|clean)${S}(out${S})?(all${S})?my${S}(cache|caches)|clear${S}(all${S})?(the${S})?caches|delete${S}(the${S})?thumbnails?(${S}cache)?)$ ]]; then
    CMD="_e_cleanup"; X_SHOW="rm -rf ~/.cache/thumbnails/*; $(_pkg_clean 2>/dev/null)"; INTENT="x-delete"; IS_DESTRUCTIVE=true
    _X 'Deletes the thumbnail cache and downloaded installer files. Your own files and apps are not touched.'
  # files
  elif [[ "$i" =~ (find|show|list)${S}(me${S})?(the${S})?(duplicate|duplicated|identical)${S}files(${S}in${S}(.+))?$ ]]; then
    loc=$(_path "${BASH_REMATCH[6]:-.}")
    CMD="_e_dupes $(_q "$loc")"; X_SHOW="find, sha256sum and sort"; INTENT="x"; _X 'Finds files with the same contents in %s.' "$(_human_path "$loc")"
  elif [[ "$i" =~ (find|show|list)${S}(me${S})?(all${S})?(the${S})?empty${S}(folders|directories|dirs)(${S}in${S}(.+))?$ ]]; then
    loc=$(_path "${BASH_REMATCH[7]:-.}"); X_DIR=$(_q "$loc")
    CMD="find $(_q "$loc") -type d -empty -not -path '*/.*' 2>/dev/null | head -200"; INTENT="x"; _X 'Lists empty folders in %s.' "$(_human_path "$loc")"
  elif [[ "$i" =~ ^(count${S}(the${S})?files|how${S}many${S}files(${S}are)?)(${S}(in|inside)${S}(.+))?$ || "$i" =~ ^how${S}many${S}files${S}(does|do)${S}(.+)${S}have$ ]]; then
    loc=$(_path "${BASH_REMATCH[6]:-${BASH_REMATCH[2]:-.}}")
    [[ "$i" =~ ^how${S}many${S}files${S}(does|do)${S}(.+)${S}have$ ]] && loc=$(_path "${BASH_REMATCH[2]}")
    X_DIR=$(_q "$loc"); CMD="find $(_q "$loc") -type f 2>/dev/null | wc -l"; INTENT="x"; _X 'Counts the files in %s, including the ones in its folders.' "$(_human_path "$loc")"
  elif [[ "$i" =~ ^how${S}(big|large)${S}is${S}(.+)$ || "$i" =~ ^(what.?s${S}the${S})?size${S}of${S}(.+)$ ]]; then
    w="${BASH_REMATCH[2]}"
    [[ "$w" =~ ^(my${S}|the${S})?(disk|drive|hard${S}drive|ssd|storage)$ ]] && { CMD="$DISK_CMD"; INTENT="disk"; return 0; }
    [[ "$w" =~ ^(this|the${S}current|my${S}current)${S}(folder|directory)$|^here$ ]] && w="."
    loc=$(_path "$w")
    CMD="du -sh $(_q "$loc")"; INTENT="disk"
  # "search for hello in all files here", "find hello in the files in documents"
  elif [[ "$i" =~ ^(search|look|find|grep)${S}(for${S})?(.+)${S}in${S}(((all|the)${S})?(the${S})?files|every${S}file|any${S}file)(${S}here|${S}in${S}(.+))?$ ]]; then
    w="${BASH_REMATCH[3]}"; loc=$(_path "${BASH_REMATCH[-1]:-.}")
    [[ "$w" =~ ^(the${S})?(word|text|phrase|string)${S}(.+)$ ]] && w="${BASH_REMATCH[3]}"
    w="${w#[\"\']}"; w="${w%[\"\']}"
    CMD="grep -rIl --exclude-dir=.git -i -- $(_q "$w") $(_q "$loc") 2>/dev/null | head -50"; INTENT="x"
    _X 'Lists the files in %s that contain "%s".' "$(_human_path "$loc")" "$w"
  elif [[ "$i" =~ ^(search|look)${S}(for${S})?(the${S})?(word|text|phrase|string)${S}(.+)${S}in${S}(.+)$ ]]; then
    w="${BASH_REMATCH[5]}"; w="${w#[\"\']}"; w="${w%[\"\']}"; loc=$(_path "${BASH_REMATCH[6]}")
    CMD="grep -rIl --exclude-dir=.git -i -- $(_q "$w") $(_q "$loc") 2>/dev/null | head -50"; INTENT="x"
    _X 'Lists the files in %s that contain "%s".' "$(_human_path "$loc")" "$w"
  elif [[ "$i" =~ ^(find|which|show|list)${S}(me${S})?files${S}(that${S})?(contain|containing|with${S}the${S}(word|text))${S}(.+)$ ]]; then
    w="${BASH_REMATCH[6]}"; loc="."
    if [[ "$w" =~ ^(.+)${S}in${S}(.+)$ ]]; then w="${BASH_REMATCH[1]}"; loc=$(_path "${BASH_REMATCH[2]}"); fi
    w="${w#[\"\']}"; w="${w%[\"\']}"
    CMD="grep -rIl --exclude-dir=.git -i -- $(_q "$w") $(_q "$loc") 2>/dev/null | head -50"; INTENT="x"
    _X 'Lists the files in %s that contain "%s".' "$(_human_path "$loc")" "$w"
  # internet
  elif [[ "$INPUT" =~ ^([Dd]ownload|[Gg]et|[Ss]ave)${S}(https?://[^[:space:]]+)$ ]]; then
    m="${BASH_REMATCH[2]}"
    CMD="mkdir -p ~/Downloads && cd ~/Downloads && curl -fLO --progress-bar $(_q "$m")"; INTENT="x"
    _X 'Downloads %s into %s.' "$m" "$(_human_path "$HOME/Downloads")"
  elif [[ "$i" =~ ^ping${S}([a-z0-9.-]+\.[a-z]{2,}|[0-9.]+)$ || "$i" =~ ^(can${S}i${S}reach|is)${S}([a-z0-9-]+\.[a-z0-9.-]+)(${S}(up|down|online|working|reachable))?$ ]]; then
    m="${BASH_REMATCH[1]}"; [[ "$i" == ping* ]] || m="${BASH_REMATCH[2]}"
    CMD="ping -c 4 $(_q "$m")"; INTENT="x"; _X 'Checks whether %s answers, 4 times.' "$m"
  elif [[ "$i" =~ (internet|network|download|wi-?fi|connection)${S}speed|speed${O}test|how${S}fast${S}is${S}(my${S}|the${S})?(internet|connection|wi-?fi|network) ]]; then
    CMD="_e_speedtest"; X_SHOW="curl speed.cloudflare.com"; INTENT="x"
    _X 'Downloads a 25 MB test file from Cloudflare and shows how fast it came in.'
  elif [[ "$i" =~ dns${S}(server|servers|settings)|what.?s${S}my${S}dns|which${S}dns ]]; then
    CMD="_e_dns"; X_SHOW="resolvectl dns"; INTENT="x"; _X 'Shows which DNS servers this computer asks for names.'
  elif [[ "$i" =~ (network${S})?(interfaces|adapters|network${S}cards)$ ]]; then
    CMD="ip -brief address 2>/dev/null || ip addr"; INTENT="network"
  elif [[ "$i" =~ ^(what.?s|how.?s|what${S}is|show${S}(me${S})?)?${O}(the${S})?weather(${S}like)?(${S}(today|now|tomorrow))?(${S}in${S}([a-z][a-z .-]*))?$ ]]; then
    m="${BASH_REMATCH[8]:-}"
    CMD="_e_weather $(printf '%q' "$m")"; X_SHOW="curl -s 'https://wttr.in/${m// /+}?format=3'"; INTENT="x"; _X 'Asks wttr.in for the weather.'
  # services and logs
  elif [[ "$i" =~ ^(show${S}|list${S})?(the${S}|all${S})?(running|active)${S}services$|^what${S}services${S}are${S}running$ ]]; then
    CMD="systemctl list-units --type=service --state=running 2>/dev/null || service --status-all 2>/dev/null"; INTENT="service-list"
  elif [[ "$i" =~ ^(show${S})?(me${S})?(the${S})?(errors|error${S}messages|problems)(${S}from|${S}since)?${S}today$|^today.?s${S}errors$ ]]; then
    CMD="journalctl -p err --since today --no-pager"; INTENT="x"; _X 'Shows the errors logged since midnight.'
  elif [[ "$i" =~ boot${S}(logs?|messages)|what${S}happened${S}(at|during)${S}boot ]]; then
    CMD="journalctl -b -n 100 --no-pager"; INTENT="x"; _X 'Shows the log messages from this boot.'
  elif [[ "$i" =~ why${S}did${S}(my${S}|the${S})?(computer|pc|laptop|system)${S}(crash|freeze|reboot|restart|shut${O}down|turn${S}off)|last${S}crash|what${S}crashed ]]; then
    CMD="journalctl -b -1 -p err -n 50 --no-pager"; INTENT="x"; _X 'Shows the errors from just before the last shutdown or crash.'
  elif [[ "$i" =~ ^(show${S})?(the${S})?logs?${S}(for|of|from)${S}([a-z0-9@._-]+)$ || "$i" =~ ^(show${S})?([a-z0-9@._-]+)${S}logs$ ]]; then
    w="${BASH_REMATCH[4]:-${BASH_REMATCH[2]}}"
    [[ "$i" =~ ^(show${S})?([a-z0-9@._-]+)${S}logs$ ]] && w="${BASH_REMATCH[2]}"
    case "$w" in system|the|my|recent|boot|error|all) return 1 ;; esac
    CMD="journalctl -u $(_q "$w") -n 50 --no-pager"; INTENT="x"; _X 'Shows the latest log messages from %s.' "$w"
  # time
  elif [[ "$i" =~ ^(show${S}(me${S})?)?(a${S}|the${S})?calendar$|^cal$ ]]; then
    CMD="cal 2>/dev/null || ncal 2>/dev/null || date"; INTENT="x"; _X "Shows this month's calendar."
  elif [[ "$i" =~ ^(set${S})?(a${S})?timer${S}(for${S})?([0-9]+)${O}(seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h)$ || "$i" =~ ^remind${S}me${S}in${S}([0-9]+)${O}(seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h)(${S}to${S}(.+))?$ || "$i" =~ ^remind${S}me${S}to${S}(.+)${S}in${S}([0-9]+)${O}(seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h)$ ]]; then
    local n u msg=""
    if [[ "$i" == *timer* ]]; then n="${BASH_REMATCH[4]}"; u="${BASH_REMATCH[5]}"
    elif [[ "$i" =~ ^remind${S}me${S}in${S}([0-9]+)${O}([a-z]+)(${S}to${S}(.+))?$ ]]; then n="${BASH_REMATCH[1]}"; u="${BASH_REMATCH[2]}"; msg="${BASH_REMATCH[4]}"
    elif [[ "$i" =~ ^remind${S}me${S}to${S}(.+)${S}in${S}([0-9]+)${O}([a-z]+)$ ]]; then msg="${BASH_REMATCH[1]}"; n="${BASH_REMATCH[2]}"; u="${BASH_REMATCH[3]}"; fi
    m="$n $u"
    CMD="_e_timer $(_ev_secs "$n" "$u") $(_q "$msg")"; X_SHOW="sleep $(_ev_secs "$n" "$u"), then $(declare -f _e_on_windows &>/dev/null && _e_on_windows && echo "a Windows message box" || echo notify-send)"; INTENT="x"
    _X 'Pops up a reminder in %s. You can keep using the terminal.' "$m"
  else
    return 1
  fi
  return 0
}
