#!/usr/bin/env bash
# e-ultra/lib/android.sh: Android apps (F-Droid, the Play Store) through Waydroid
#
# Waydroid runs Android in a container on a Wayland desktop. e installs it the
# way your system prefers, sets it up once, starts it, then gets the app.

E_WAYDROID_CFG="${E_WAYDROID_CFG:-/var/lib/waydroid/waydroid.cfg}"
E_FDROID_APK_URL="${E_FDROID_APK_URL:-https://f-droid.org/F-Droid.apk}"

_android_pretty() {
  case "$1" in
    fdroid)      echo "F-Droid" ;;
    playstore)   echo "Google Play Store" ;;
    aurorastore) echo "Aurora Store" ;;
    *)           echo "$1" ;;
  esac
}

# the command that installs Waydroid on this system (fails if e doesn't know one)
_android_install_cmd() {
  if declare -f _nixos_is &>/dev/null && _nixos_is; then
    echo "_nixos_enable virtualisation.waydroid.enable true"; return 0
  fi
  local rc=2
  declare -f _pkg_exists &>/dev/null && { _pkg_exists waydroid; rc=$?; }
  if (( rc == 0 )); then _pkg install waydroid; return 0; fi
  case "${E_PKG_MGR:-}" in
    pacman) echo "_src_install aur waydroid" ;;
    apt)    echo "curl -fsSL https://repo.waydro.id | sudo bash && sudo apt-get install -y waydroid" ;;
    *)      return 1 ;;
  esac
}

_android_running() { waydroid status 2>/dev/null | grep -q 'Session:.*RUNNING'; }

# set up Waydroid if needed, then get NAME (fdroid, playstore, aurorastore) or just open it
_e_android_app() {
  local name="${1:-}" c i gapps=0 apk
  [[ "$name" == playstore ]] && gapps=1
  if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    _t "Waydroid needs a Wayland desktop (like Plasma or GNOME on Wayland). This session isn't Wayland, so Android may not start."; echo
  fi
  if ! command -v waydroid &>/dev/null; then
    if ! c=$(_android_install_cmd); then
      _t "e can't install Waydroid on this system by itself. See https://docs.waydro.id"; echo
      return 1
    fi
    _t 'Installing Waydroid first...'; echo
    eval "$c" || return 1
    hash -r
    command -v waydroid &>/dev/null || { _t "Waydroid didn't install. See https://docs.waydro.id"; echo; return 1; }
  fi
  if [[ ! -e "$E_WAYDROID_CFG" ]] || { (( gapps )) && ! grep -q GAPPS "$E_WAYDROID_CFG" 2>/dev/null; }; then
    _t 'Setting up Waydroid. It downloads Android once (about 1 GB), so this takes a while...'; echo
    if (( gapps )); then sudo waydroid init -s GAPPS -f || return 1
    else sudo waydroid init || return 1
    fi
  fi
  if command -v systemctl &>/dev/null && ! systemctl is-active --quiet waydroid-container 2>/dev/null; then
    sudo systemctl enable --now waydroid-container >/dev/null 2>&1 || true
  fi
  if ! _android_running; then
    _t 'Starting Android...'; echo
    if command -v setsid &>/dev/null; then (setsid waydroid session start >/dev/null 2>&1 &)
    else (nohup waydroid session start >/dev/null 2>&1 &)
    fi
    for (( i = 0; i < ${E_WAYDROID_WAIT:-90}; i++ )); do _android_running && break; sleep 1; done
  fi
  case "$name" in
    fdroid|aurorastore)
      mkdir -p "$HOME/Downloads"; apk="$HOME/Downloads/F-Droid.apk"
      _t 'Downloading F-Droid...'; echo
      if command -v curl &>/dev/null; then curl -fL --progress-bar -o "$apk" "$E_FDROID_APK_URL" || return 1
      elif command -v wget &>/dev/null; then wget -q -O "$apk" "$E_FDROID_APK_URL" || return 1
      else _t 'Downloading needs curl. Get it with: e install curl'; echo; return 1
      fi
      waydroid app install "$apk" || return 1
      _t 'F-Droid is installed. Open it from your app menu, or run: waydroid app launch org.fdroid.fdroid'; echo
      [[ "$name" == aurorastore ]] && { _t 'Aurora Store is in F-Droid: open F-Droid and search for Aurora Store.'; echo; }
      ;;
    playstore)
      _t 'The Play Store is ready. Open Waydroid from your app menu and sign in with your Google account.'; echo
      _t "If Google says this device isn't certified, see https://docs.waydro.id/faq/google-play-certification"; echo
      ;;
    "")
      _t 'Waydroid is ready. Open it from your app menu.'; echo ;;
    *)
      _t 'Waydroid is ready. Get the app for %s as an .apk file and run: waydroid app install FILE.apk' "$(_android_pretty "$name")"; echo ;;
  esac
}
