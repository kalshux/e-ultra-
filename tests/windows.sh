#!/usr/bin/env bash
# e ultra on real Windows (Git Bash). CI runs this on windows-latest.
# tests/run.sh covers what e picks with stand-ins for the Windows tools;
# this runs the real commands and checks what they print.
set -u
E="$(cd "$(dirname "$0")/.." && pwd)/e"
pass=0 fail=0
run() { bash "$E" "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
has() {
  local want="$1"; shift
  local got; got=$(run "$@" </dev/null)
  if [[ "$got" == *"$want"* ]]; then pass=$((pass+1)); echo "ok    e $*"
  else fail=$((fail+1)); printf 'FAIL  e %s\n      want: *%s*\n      got:\n%s\n' "$*" "$want" "$got"; fi
}
check() { if eval "$1"; then pass=$((pass+1)); echo "ok    $2"; else fail=$((fail+1)); echo "FAIL  $2"; fi; }

has "e $(sed -n 's/^VERSION="\(.*\)"/\1/p' "$E")" --version
has "GB used of"           "how much ram do i have"
has "Used GB"              disk space
has "Windows"              about this computer
has "days,"                how long has the computer been on
has "cores"                how many cores
has "IPv4"                 what is my ip
has "Name"                 list services
has "LISTENING"            open ports
has "winget install --id Mozilla.Firefox -e" -n install firefox
has "taskkill /IM chrome.exe" -n close chrome
has "shutdown /s /t 600"   -n shutdown in 10 minutes
has "doesn't do this on Windows yet" show temperature

# a VM is VirtualBox (installed with winget when it isn't there)
WISO="$(mktemp -d)/test.iso"; head -c 4096 /dev/zero > "$WISO"
check 'o=$(run -n run "$WISO" in a vm </dev/null); [[ "$o" == *Oracle.VirtualBox* || "$o" == *"VBoxManage createvm"* ]]' "a vm on Windows: VirtualBox"

# /flags reach the program: ipconfig answers instead of complaining
has "DNS"                  flush dns

# a window: open notepad, bring it to the front, maximize it, then close it
notepad.exe & sleep 3
has "notepad"              list open windows
run maximize notepad </dev/null >/dev/null
check 'powershell.exe -NoProfile -Command "Add-Type -TypeDefinition '"'"'using System; using System.Runtime.InteropServices; public class Z { [DllImport(\"user32.dll\")] public static extern bool IsZoomed(IntPtr h); }'"'"'; [Z]::IsZoomed((Get-Process notepad | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1).MainWindowHandle)" | grep -qi true' "maximize notepad"
echo y | bash "$E" close notepad >/dev/null 2>&1; sleep 2
check '! tasklist //FI "IMAGENAME eq notepad.exe" | grep -qi notepad' "close notepad"

# dark mode writes the setting Windows reads, and light mode puts it back
run turn on dark mode </dev/null >/dev/null
check 'powershell.exe -NoProfile -Command "(Get-ItemProperty HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize).AppsUseLightTheme" | grep -q 0' "dark mode"
run turn on light mode </dev/null >/dev/null
check 'powershell.exe -NoProfile -Command "(Get-ItemProperty HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize).AppsUseLightTheme" | grep -q 1' "light mode"

# a screenshot lands in ~/Pictures
mkdir -p "$HOME/Pictures"; rm -f "$HOME"/Pictures/Screenshot-*.png
run take a screenshot </dev/null
check 'ls "$HOME"/Pictures/Screenshot-*.png >/dev/null 2>&1' "screenshot saved"

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))
