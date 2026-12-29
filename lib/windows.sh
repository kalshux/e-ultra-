#!/usr/bin/env bash
# e-ultra/lib/windows.sh: e on Microsoft Windows, in Git Bash (or MSYS2/Cygwin)
#
# Windows has no free, nmcli or systemctl, so requests are answered with what
# Windows does have: winget for apps, PowerShell, netsh, taskkill, shutdown and
# the ms-settings: pages. _windows_match runs before the Linux rules in e.
# Inside WSL, e is on Linux: it opens files with wslview or explorer.exe
# (lib/distro.sh) and uses clip.exe for the clipboard (lib/everyday.sh).
# shellcheck disable=SC2034  # sets CMD, INTENT, PKG and the rest for e

_e_on_windows() {
  [[ "${E_OS:-}" == windows ]] && return 0
  [[ -n "${E_OS:-}" ]] && return 1
  case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac
  return 1
}

# Windows programs take /flags: keep Git Bash from turning them into paths
_w() { MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "$@"; }
_ps() { _w powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$1"; }
_winpath() { if command -v cygpath &>/dev/null; then cygpath -w "$1"; else printf '%s\n' "$1"; fi; }
_win_start() { _w cmd.exe /c start "" "$@"; }

# ── apps: winget IDs for what people type ────────────────────────────────────
_win_app_id() {
  case "${1,,}" in
    firefox) echo Mozilla.Firefox ;;              chrome|google\ chrome) echo Google.Chrome ;;
    edge|microsoft\ edge) echo Microsoft.Edge ;;   brave|brave\ browser) echo Brave.Brave ;;
    vlc) echo VideoLAN.VLC ;;                     obs|obs\ studio) echo OBSProject.OBSStudio ;;
    discord) echo Discord.Discord ;;              spotify) echo Spotify.Spotify ;;
    steam) echo Valve.Steam ;;                    vs\ code|vscode|visual\ studio\ code|code) echo Microsoft.VisualStudioCode ;;
    git) echo Git.Git ;;                          python|python3) echo Python.Python.3.12 ;;
    node|nodejs|node.js) echo OpenJS.NodeJS.LTS ;; 7zip|7-zip) echo 7zip.7zip ;;
    gimp) echo GIMP.GIMP ;;                       libreoffice|libre\ office) echo TheDocumentFoundation.LibreOffice ;;
    telegram) echo Telegram.TelegramDesktop ;;    zoom) echo Zoom.Zoom ;;
    slack) echo SlackTechnologies.Slack ;;        notepad++|notepad\ plus\ plus) echo Notepad++.Notepad++ ;;
    powertoys) echo Microsoft.PowerToys ;;        windows\ terminal|terminal) echo Microsoft.WindowsTerminal ;;
    balena\ etcher|etcher) echo Balena.Etcher ;;  rufus) echo Rufus.Rufus ;;
    blender) echo BlenderFoundation.Blender ;;    audacity) echo Audacity.Audacity ;;
    thunderbird) echo Mozilla.Thunderbird ;;      krita) echo KDE.Krita ;;
    inkscape) echo Inkscape.Inkscape ;;           handbrake) echo HandBrake.HandBrake ;;
    whatsapp) echo 9NKSQGP7F2NH ;;                teams|microsoft\ teams) echo Microsoft.Teams ;;
    epic\ games|epic\ games\ launcher) echo EpicGames.EpicGamesLauncher ;;
    *) return 1 ;;
  esac
}
# the .exe a running app shows up as
_win_exe() {
  case "${1,,}" in
    chrome|google\ chrome) echo chrome.exe ;;  edge|microsoft\ edge) echo msedge.exe ;;
    vs\ code|vscode|code) echo Code.exe ;;      word) echo WINWORD.EXE ;;  excel) echo EXCEL.EXE ;;
    powerpoint) echo POWERPNT.EXE ;;            teams) echo ms-teams.exe ;; file\ explorer|explorer) echo explorer.exe ;;
    obs|obs\ studio) echo obs64.exe ;;          *.exe) echo "$1" ;;  *) echo "${1// /}.exe" ;;
  esac
}
# "vlc, gimp and obs studio" → one name per line
_win_names() {
  local s="$1"
  s="${s//, and / , }"; s="${s// and /,}"; s="${s//&/,}"
  local IFS=,; local n
  for n in $s; do n="${n#"${n%%[![:space:]]*}"}"; n="${n%"${n##*[![:space:]]}"}"; [[ -n "$n" ]] && echo "$n"; done
}
_win_need_winget() {
  command -v winget &>/dev/null && return 0
  _t 'Installing apps on Windows needs winget. Get "App Installer" from the Microsoft Store.'; echo; return 1
}

# ── things that are a few lines of PowerShell ────────────────────────────────
_win_mem() { _ps '$o=Get-CimInstance Win32_OperatingSystem; "{0:N1} GB used of {1:N1} GB" -f (($o.TotalVisibleMemorySize-$o.FreePhysicalMemory)/1MB), ($o.TotalVisibleMemorySize/1MB)'; }
_win_top() { if [[ "$1" == cpu ]]; then _ps 'Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name,@{n="CPU s";e={[int]$_.CPU}} | Format-Table -AutoSize'
             else _ps 'Get-Process | Sort-Object WS -Descending | Select-Object -First 10 Name,@{n="MB";e={[int]($_.WS/1MB)}} | Format-Table -AutoSize'; fi; }
_win_disk() { _ps 'Get-PSDrive -PSProvider FileSystem | Where-Object Used | Select-Object Name,@{n="Used GB";e={[math]::Round($_.Used/1GB,1)}},@{n="Free GB";e={[math]::Round($_.Free/1GB,1)}} | Format-Table -AutoSize'; }
_win_ip() { _w ipconfig | grep -E 'adapter|IPv4' | sed 's/\r$//'; }
_win_online() {
  if _w ping -n 1 -w 2000 1.1.1.1 >/dev/null 2>&1; then
    if _w ping -n 1 -w 2000 example.com >/dev/null 2>&1; then _t 'Online. Internet and DNS both work.'; else _t 'Connected, but names are not resolving (DNS problem).'; fi
  else _t 'Offline. Check your Wi-Fi or cable.'; fi
  echo
}
_win_battery() { _ps '$b=Get-CimInstance Win32_Battery; if ($b) { "$($b.EstimatedChargeRemaining)%" } else { "No battery found (this looks like a desktop)." }'; }
_win_about() { _ps '$o=Get-CimInstance Win32_OperatingSystem; $c=Get-CimInstance Win32_Processor | Select-Object -First 1; "$($o.Caption) $($o.Version)"; $c.Name.Trim(); "{0:N1} GB memory" -f ($o.TotalVisibleMemorySize/1MB); "Computer name: $env:COMPUTERNAME"'; }
_win_uptime() { _ps '$u=(Get-Date)-(Get-CimInstance Win32_OperatingSystem).LastBootUpTime; "{0} days, {1} hours, {2} minutes" -f $u.Days,$u.Hours,$u.Minutes'; }
_win_cpu() { _ps '$c=Get-CimInstance Win32_Processor | Select-Object -First 1; $c.Name.Trim(); "$($c.NumberOfCores) cores, $($c.NumberOfLogicalProcessors) threads"'; }
_win_gpu() { _ps '(Get-CimInstance Win32_VideoController).Name'; }
_win_res() { _ps 'Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name): $($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution), $($_.CurrentRefreshRate) Hz" }'; }
_win_windows() { _ps 'Get-Process | Where-Object MainWindowTitle | Select-Object @{n="App";e={$_.ProcessName}},@{n="Window";e={$_.MainWindowTitle}} | Format-Table -AutoSize'; }
_win_services() { _ps 'Get-Service | Where-Object Status -eq Running | Select-Object -First 25 Name,DisplayName | Format-Table -AutoSize'; }
_win_wifi_pass() {
  local ssid
  ssid=$(_w netsh wlan show interfaces | sed 's/\r$//' | grep -E '^\s*SSID\s*:' | head -1 | sed 's/^[^:]*: *//')
  [[ -n "$ssid" ]] || { _t "You're not connected to Wi-Fi."; echo; return 1; }
  echo "$ssid"
  _w netsh wlan show profile name="$ssid" key=clear | sed 's/\r$//' | grep -E 'Key Content'
}
# 2% a key press: up and down press the volume keys
_win_volume() {
  case "$1" in
    up)     _ps '$w=New-Object -ComObject WScript.Shell; 1..5 | ForEach-Object { $w.SendKeys([char]175) }' ;;
    down)   _ps '$w=New-Object -ComObject WScript.Shell; 1..5 | ForEach-Object { $w.SendKeys([char]174) }' ;;
    mute|unmute) _ps '(New-Object -ComObject WScript.Shell).SendKeys([char]173)' ;;
    set)    _ps "\$w=New-Object -ComObject WScript.Shell; 1..50 | ForEach-Object { \$w.SendKeys([char]174) }; 1..$(( $2 / 2 )) | ForEach-Object { \$w.SendKeys([char]175) }" ;;
  esac
}
_win_brightness() {
  local n
  case "$1" in up) n='[math]::Min(100,$c+10)' ;; down) n='[math]::Max(0,$c-10)' ;; set) n="$2" ;; esac
  _ps "\$c=(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness -ErrorAction Stop).CurrentBrightness; \$n=$n; Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods | Invoke-CimMethod -MethodName WmiSetBrightness -Arguments @{Timeout=1;Brightness=[byte]\$n} | Out-Null; \"\$n%\"" 2>/dev/null \
    || { _t "This screen's brightness can't be changed from here (no backlight found)."; echo; return 1; }
}
_win_screenshot() {
  local dir="$HOME/Pictures" f
  mkdir -p "$dir"; f="$dir/Screenshot-$(date +%Y-%m-%d-%H%M%S).png"
  _ps "Add-Type -AssemblyName System.Windows.Forms,System.Drawing; \$b=[System.Windows.Forms.SystemInformation]::VirtualScreen; \$i=New-Object System.Drawing.Bitmap \$b.Width,\$b.Height; \$g=[System.Drawing.Graphics]::FromImage(\$i); \$g.CopyFromScreen(\$b.Left,\$b.Top,0,0,\$i.Size); \$i.Save('$(_winpath "$f")')" \
    && { _t 'Saved to %s' "$f"; echo; }
}
_win_dark() {
  local v=0; [[ "$1" == off ]] && v=1
  _ps "\$k='HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize'; Set-ItemProperty \$k AppsUseLightTheme $v; Set-ItemProperty \$k SystemUsesLightTheme $v"
}
_win_wallpaper() {
  [[ -f "$1" ]] || { _t "Can't find %s." "$1"; echo; return 1; }
  _ps "Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class EW { [DllImport(\"user32.dll\", CharSet=CharSet.Unicode)] public static extern int SystemParametersInfo(int a, int b, string c, int d); }'; [EW]::SystemParametersInfo(20, 0, '$(_winpath "$1")', 3) | Out-Null" \
    && { _t 'Wallpaper set.'; echo; }
}
_win_popup() { _ps "Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('${1//\'/\'\'}', 'e ultra') | Out-Null"; }

# window actions with user32: _win_window fullscreen|maximize|focus|close [APP]
# (no APP: the window in front, which is usually this terminal)
_win_window() {
  local act="$1" app="${2:-}" pick
  if [[ -n "$app" ]]; then pick="\$p=Get-Process -Name '${app//\'/\'\'}' -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1; if (-not \$p) { Write-Output '$(_t 'No open window matches %s.' "${app//\'/\'\'}")'; exit 1 }; \$h=\$p.MainWindowHandle"
  else pick="\$h=[EW]::GetForegroundWindow()"; fi
  local run
  case "$act" in
    maximize)   run="if ([EW]::IsZoomed(\$h)) { [void][EW]::ShowWindow(\$h,9) } else { [void][EW]::ShowWindow(\$h,3) }" ;;
    focus)      run="if ([EW]::IsIconic(\$h)) { [EW]::ShowWindow(\$h,9) | Out-Null }; [EW]::SetForegroundWindow(\$h) | Out-Null" ;;
    fullscreen) run="[EW]::SetForegroundWindow(\$h) | Out-Null; Start-Sleep -Milliseconds 200; (New-Object -ComObject WScript.Shell).SendKeys('{F11}')" ;;
    close)      run="[EW]::PostMessage(\$h,0x10,[IntPtr]::Zero,[IntPtr]::Zero) | Out-Null" ;;
  esac
  # Windows only lets a program bring another to the front right after a key press: Alt is pressed first
  [[ "$act" == focus || "$act" == fullscreen ]] && run="(New-Object -ComObject WScript.Shell).SendKeys('%'); $run"
  _ps "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class EW { [DllImport(\"user32.dll\")] public static extern bool ShowWindow(IntPtr h, int c); [DllImport(\"user32.dll\")] public static extern bool SetForegroundWindow(IntPtr h); [DllImport(\"user32.dll\")] public static extern IntPtr GetForegroundWindow(); [DllImport(\"user32.dll\")] public static extern bool IsZoomed(IntPtr h); [DllImport(\"user32.dll\")] public static extern bool IsIconic(IntPtr h); [DllImport(\"user32.dll\")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l); }'; $pick; $run"
}
_win_window_show() {
  local w="${2:-the window in front}"
  case "$1" in
    maximize)   echo "powershell ShowWindow($w, SW_MAXIMIZE)" ;;
    focus)      echo "powershell SetForegroundWindow($w)" ;;
    fullscreen) echo "powershell SetForegroundWindow($w), then F11" ;;
    close)      echo "powershell PostMessage($w, WM_CLOSE)" ;;
  esac
}

# ms-settings: pages for "open X settings"
_win_settings_page() {
  case "$1" in
    wifi|wi-fi|wireless) echo network-wifi ;; network|internet) echo network ;; bluetooth) echo bluetooth ;;
    display|screen|monitor) echo display ;;  sound|audio) echo sound ;;  update|updates|windows\ update) echo windowsupdate ;;
    privacy) echo privacy ;;  apps) echo appsfeatures ;;  storage|disk) echo storagesense ;;  power|battery) echo powersleep ;;
    mouse) echo mousetouchpad ;;  keyboard|typing) echo typing ;;  printer|printers) echo printers ;;
    date|time|date\ and\ time) echo dateandtime ;;  language|region) echo regionlanguage ;;  accounts|account) echo accounts ;;
    notifications) echo notifications ;;  background|wallpaper|personalization) echo personalization-background ;;
    themes|theme|colors|dark\ mode) echo personalization-colors ;;  default\ apps) echo defaultapps ;;  night\ light) echo nightlight ;;
    "") echo "" ;;  *) return 1 ;;
  esac
}

# set CMD and the rest for a Windows request, or return 1 to let the Linux rules try
_windows_match() {
  local i="$I" S='[[:space:]]+' m n id ids="" names="" w
  # apps
  if [[ "$i" =~ ^(install|get|download)${S}(.+)$ ]] && m="${BASH_REMATCH[2]}" && [[ ! "$m" =~ ^(the${S})?(windows${S})?updates?$|^(it|that|this)$ && ! "$m" =~ (https?://|\.(exe|msi|zip|iso)$) ]]; then
    _win_need_winget >/dev/null || { CMD="_win_need_winget"; INTENT="x"; return 0; }
    while IFS= read -r n; do
      id=$(_win_app_id "$n") && w="winget install --id $id -e" || w="winget install $(_q "$n")"
      ids+="${ids:+ && }$w --accept-package-agreements --accept-source-agreements"; names+="${names:+ }${n// /-}"
    done < <(_win_names "$m")
    CMD="$ids"; PKG="$names"; INTENT="package-install"; return 0
  elif [[ "$i" =~ ^(uninstall|remove|delete)${S}(the${S}app${S}|the${S}program${S})?(.+)$ ]] && m="${BASH_REMATCH[3]}" && [[ ! "$m" =~ \.|/ ]] && { _win_app_id "${m%% and *}" >/dev/null || [[ "$i" =~ ^uninstall|the${S}(app|program) ]]; }; then
    _win_need_winget >/dev/null || { CMD="_win_need_winget"; INTENT="x"; return 0; }
    while IFS= read -r n; do
      id=$(_win_app_id "$n") && w="winget uninstall --id $id -e" || w="winget uninstall $(_q "$n")"
      ids+="${ids:+ && }$w"; names+="${names:+ }${n// /-}"
    done < <(_win_names "$m")
    CMD="$ids"; PKG="$names"; INTENT="package-remove"; return 0
  elif [[ "$i" =~ ^(update|upgrade)(${S}(everything|all|all${S}(my${S})?apps|my${S}apps|apps|programs|my${S}(computer|pc)|the${S}(computer|pc)))?(${S}(and|then)${S}(restart|reboot|shut[[:space:]]*down|turn${S}off|power${S}off))?$ ]]; then
    _win_need_winget >/dev/null || { CMD="_win_need_winget"; INTENT="x"; return 0; }
    CMD="winget upgrade --all --accept-package-agreements --accept-source-agreements"; INTENT="x-install"
    _X 'Updates every app winget knows about. Windows itself updates in Settings: e open windows update'
    w=""; [[ "$i" =~ (restart|reboot)$ ]] && { w="/r"; INTENT="package-update-reboot"; }
    [[ "$i" =~ (down|off)$ ]] && { w="/s"; INTENT="package-update-off"; }
    [[ -n "$w" ]] && { X_SHOW="$CMD && shutdown $w /t 0"; CMD="$CMD && _w shutdown $w /t 0"; }
    return 0
  elif [[ "$i" =~ ^(update|check${S}for${S}updates${S}(for${S})?)windows$|^(open${S})?windows${S}update$|^install${S}(windows${S})?updates$ ]]; then
    CMD="_win_start ms-settings:windowsupdate"; X_SHOW="start ms-settings:windowsupdate"; INTENT="x"; _X 'Opens %s.' "Windows Update"; return 0
  elif [[ "$i" =~ ^(check${S}for|are${S}there|any)${S}(app${S})?updates$|^(list|show)${S}(available${S})?updates$ ]]; then
    _win_need_winget >/dev/null || { CMD="_win_need_winget"; INTENT="x"; return 0; }
    CMD="winget upgrade"; INTENT="x"; _X 'Lists the apps that have updates. Install them with: e update everything'; return 0
  elif [[ "$i" =~ ^(search|look)${S}(for${S})?(an${S}|the${S})?(app|apps|program|package)${S}(called${S}|named${S})?(.+)$|^search${S}winget${S}for${S}(.+)$ ]]; then
    n="${BASH_REMATCH[6]:-${BASH_REMATCH[7]}}"; CMD="winget search $(_q "$n")"; PKG="$n"; INTENT="package-search"; return 0
  elif [[ "$i" =~ ^(is|check${S}if)${S}(.+)${S}installed$|^do${S}i${S}have${S}(.+)(${S}installed)?$ ]]; then
    n="${BASH_REMATCH[2]:-${BASH_REMATCH[3]}}"
    if command -v "$n" &>/dev/null; then CMD="command -v $(_q "$n")"; else id=$(_win_app_id "$n") && CMD="winget list --id $id -e" || CMD="winget list $(_q "$n")"; fi
    PKG="$n"; INTENT="check-installed"; X_SHOW="$CMD"; return 0
  # system
  elif [[ "$i" =~ ^(how${S}much${S}(ram|memory)|(ram|memory)(${S}usage|${S}use)?|free${S}memory|memory${S}left)(${S}(do${S}i${S}have|is${S}(free|used|left)))?$|^(mem|ram|memory)$ ]]; then
    CMD="_win_mem"; X_SHOW="powershell Get-CimInstance Win32_OperatingSystem"; INTENT="x"; _X 'Shows how much memory is in use.'; return 0
  elif [[ "$i" =~ (eating|using|hogging|taking)${S}(up${S})?(all${S})?(my${S}|the${S})?(ram|memory|cpu|processor)|^(top|htop|task${S}manager${S}list)(${S}(by${S})?(cpu|memory|ram|processor))?$|^(top|biggest)${S}(cpu|memory|ram)(${S}(users|apps|programs|processes))?$ ]]; then
    m=mem; [[ "$i" =~ cpu|processor ]] && m=cpu
    CMD="_win_top $m"; X_SHOW="powershell Get-Process | Sort-Object $([[ $m == cpu ]] && echo CPU || echo WS) -Descending"; INTENT="x"
    if [[ "$m" == cpu ]]; then _X 'Lists the programs using the most CPU.'; else _X 'Lists the programs using the most memory.'; fi; return 0
  elif [[ "$i" =~ (how${S}much|free|disk|storage)${S}(disk${S})?(space|storage)|^(disk|storage|space|df)$|space${S}(do${S}i${S}have|left)|is${S}my${S}disk${S}full ]]; then
    CMD="_win_disk"; X_SHOW="powershell Get-PSDrive -PSProvider FileSystem"; INTENT="x"; _X 'Shows how full each disk is.'; return 0
  elif [[ "$i" =~ ^(what.?s${S}|what${S}is${S}|show${S}(me${S})?)?(my${S}|the${S})?(local${S})?ip(${S}address)?$ ]]; then
    CMD="_win_ip"; X_SHOW="ipconfig"; INTENT="x"; _X "Shows this computer's IP address on your network."; return 0
  elif [[ "$i" =~ (am${S}i${S}(online|connected)|internet${S}(working|down|up)|is${S}the${S}internet|check${S}(the${S})?(internet|connection)|no${S}internet) ]]; then
    CMD="_win_online"; X_SHOW="ping -n 1 1.1.1.1, then example.com"; INTENT="x"; _X 'Checks whether you can reach the internet.'; return 0
  elif [[ "$i" =~ (wifi|wi-fi)${S}password|password${S}(of|for)${S}(the${S}|my${S})?(wifi|wi-fi) ]]; then
    CMD="_win_wifi_pass"; X_SHOW="netsh wlan show profile name=… key=clear"; INTENT="x"; _X 'Shows the name and password of the Wi-Fi you are connected to.'; return 0
  elif [[ "$i" =~ (wifi|wi-fi|wireless)${S}(networks|list|nearby|available)|(available|nearby)${S}(wifi|wi-fi|networks) ]]; then
    CMD="_w netsh wlan show networks"; X_SHOW="netsh wlan show networks"; INTENT="x"; _X 'Lists Wi-Fi networks in range.'; return 0
  elif [[ "$INPUT" =~ ^[Cc]onnect${S}to${S}([Ww]i-?[Ff]i${S}|the${S}network${S})?(.+)$ ]]; then
    n="${BASH_REMATCH[2]}"; CMD="_w netsh wlan connect name=$(_q "$n")"; X_SHOW="netsh wlan connect name=$(_q "$n")"; INTENT="x"; _X 'Connects to the saved Wi-Fi network %s.' "$n"; return 0
  elif [[ "$i" =~ ^((show|check|what.?s)${S}(my${S}|the${S})?)?battery(${S}(level|life|status|percentage|left))?$|how${S}much${S}battery ]]; then
    CMD="_win_battery"; X_SHOW="powershell Get-CimInstance Win32_Battery"; INTENT="x"; _X 'Shows how charged the battery is.'; return 0
  elif [[ "$i" =~ ^(about${S}this${S}(computer|pc)|system${S}info(rmation)?|(what${S})?(windows${S})?version(${S}of${S}windows)?(${S}(am${S}i${S}(on|running)|do${S}i${S}have))?|what${S}(windows|os)${S}(am${S}i${S}(on|running)|is${S}this)|specs|my${S}specs|computer${S}specs)$ ]]; then
    CMD="_win_about"; X_SHOW="powershell Get-CimInstance Win32_OperatingSystem, Win32_Processor"; INTENT="x"; _X 'Shows your Windows version, processor and memory.'; return 0
  elif [[ "$i" =~ uptime|how${S}long${S}(has${S})?(the${S}|my${S})?(computer|pc|it)${S}been${S}on|since${S}(last${S})?(boot|restart) ]]; then
    CMD="_win_uptime"; X_SHOW="powershell (Get-Date) - LastBootUpTime"; INTENT="x"; _X 'Shows how long the computer has been on.'; return 0
  elif [[ "$i" =~ (what${S}(cpu|processor)|how${S}many${S}cores|^(cpu|processor)(${S}info)?$) ]]; then
    CMD="_win_cpu"; X_SHOW="powershell Get-CimInstance Win32_Processor"; INTENT="x"; _X 'Counts the processor cores.'; return 0
  elif [[ "$i" =~ (what${S}(gpu|graphics${S}card|video${S}card)|^(gpu|graphics${S}card)$) ]]; then
    CMD="_win_gpu"; X_SHOW="powershell Get-CimInstance Win32_VideoController"; INTENT="x"; _X 'Shows your graphics card.'; return 0
  elif [[ "$i" =~ (screen|display|monitor)${S}(resolution|size)|^(what.?s${S})?(my${S}|the${S})?resolution ]]; then
    CMD="_win_res"; X_SHOW="powershell Get-CimInstance Win32_VideoController"; INTENT="x"; _X 'Shows the resolution of each screen.'; return 0
  elif [[ "$i" =~ ^(list|show)(${S}me)?(${S}(all|my|the))?(${S}open)?${S}(windows|apps|programs)$|^what${S}(windows|apps|programs)${S}(are${S})?(open|running)$ ]]; then
    CMD="_win_windows"; X_SHOW="powershell Get-Process | Where-Object MainWindowTitle"; INTENT="x"; _X 'Lists the apps that have windows open.'; return 0
  elif [[ "$i" =~ ^(list|show)(${S}(all|my|the))?${S}(running${S})?(processes|tasks)$|^(ps|tasks|processes|task${S}list)$ ]]; then
    CMD="_w tasklist"; X_SHOW="tasklist"; INTENT="x"; _X 'Lists every running program.'; return 0
  elif [[ "$i" =~ ^(list|show)(${S}(all|my|the))?${S}(running${S})?services$|^services$ ]]; then
    CMD="_win_services"; X_SHOW="powershell Get-Service"; INTENT="x"; _X 'Lists running background services.'; return 0
  elif [[ "$i" =~ ^(turn|switch)${S}(on|off)${S}(the${S}|my${S})?(wifi|wi-fi|bluetooth|airplane${S}mode)$|^(wifi|wi-fi|bluetooth|airplane${S}mode)${S}(on|off)$|^(enable|disable)${S}(the${S}|my${S})?(wifi|wi-fi|bluetooth|airplane${S}mode)$ ]]; then
    case "$i" in *blue*) m=bluetooth; n=bluetooth ;; *airplane*) m=network-airplanemode; n="airplane mode" ;; *) m=network-wifi; n=Wi-Fi ;; esac
    CMD="_win_start ms-settings:$m"; X_SHOW="start ms-settings:$m"; INTENT="x"
    _X 'Opens %s. Windows only lets you switch it there.' "$(_t 'Settings') ($n)"; return 0
  elif [[ "$i" =~ (listening|open)${S}(on${S})?ports?|ports?${S}(are${S})?(open|listening)|^(which|what)${S}ports ]]; then
    CMD="_w netstat -ano | grep LISTENING"; X_SHOW="netstat -ano | findstr LISTENING"; INTENT="x"; _X 'Lists the network ports programs are listening on.'; return 0
  elif [[ "$i" =~ ^(flush|clear|reset)${S}(the${S})?dns(${S}cache)?$ ]]; then
    CMD="_w ipconfig /flushdns"; X_SHOW="ipconfig /flushdns"; INTENT="x"; _X 'Clears the DNS cache, which fixes some sites not loading.'; return 0
  # power
  elif [[ "$i" =~ ^lock(${S}(the${S}|my${S})?(screen|computer|pc|laptop))?$ ]]; then
    CMD="_w rundll32.exe user32.dll,LockWorkStation"; X_SHOW="rundll32.exe user32.dll,LockWorkStation"; INTENT="lock"; return 0
  elif [[ "$i" =~ ^(cancel|stop|abort)${S}(the${S})?(shutdown|restart|reboot) ]]; then
    CMD="_w shutdown /a"; X_SHOW="shutdown /a"; INTENT="power-cancel"; return 0
  elif [[ "$i" =~ ^(shut[[:space:]]*down|power${S}off|turn${S}off|restart|reboot)(${S}((the|my|this)${S})?(computer|pc|laptop))?${S}in${S}([0-9]+)${S}(min|mins|minutes|hour|hours|hr|hrs)$ ]]; then
    MINS="${BASH_REMATCH[6]}"; [[ "${BASH_REMATCH[7]}" == h* ]] && MINS=$(( MINS * 60 ))
    if [[ "$i" =~ ^(restart|reboot) ]]; then w=/r; else w=/s; fi
    CMD="_w shutdown $w /t $(( MINS * 60 ))"; X_SHOW="shutdown $w /t $(( MINS * 60 ))"; INTENT="power-later"; IS_DESTRUCTIVE=true; return 0
  elif [[ "$i" =~ ^(restart|reboot)(${S}now)?(${S}((the|my|this)${S})?(computer|pc|laptop))?(${S}now)?$ ]]; then
    CMD="_w shutdown /r /t 0"; X_SHOW="shutdown /r /t 0"; INTENT="power-reboot"; IS_DESTRUCTIVE=true; return 0
  elif [[ "$i" =~ ^(shut[[:space:]]*down|power${S}off|turn${S}off)(${S}now)?(${S}((the|my|this)${S})?(computer|pc|laptop))?(${S}now)?$ ]]; then
    CMD="_w shutdown /s /t 0"; X_SHOW="shutdown /s /t 0"; INTENT="power-off"; IS_DESTRUCTIVE=true; return 0
  elif [[ "$i" =~ ^(sleep|suspend)(${S}((the|my|this)${S})?(computer|pc|laptop))?$ ]]; then
    CMD="_w rundll32.exe powrprof.dll,SetSuspendState 0,1,0"; X_SHOW="rundll32.exe powrprof.dll,SetSuspendState 0,1,0"; INTENT="power-sleep"; IS_DESTRUCTIVE=true; return 0
  elif [[ "$i" =~ ^(log[[:space:]]*out|sign[[:space:]]*out|log${S}me${S}out|sign${S}me${S}out)$ ]]; then
    CMD="_w shutdown /l"; X_SHOW="shutdown /l"; INTENT="x-power"; IS_DESTRUCTIVE=true; _X 'Logs you out. Save your work first.'; return 0
  # closing and opening
  elif [[ "$i" =~ ^(restart|reset)${S}(the${S})?(explorer|taskbar|file${S}explorer|start${S}menu)$ ]]; then
    CMD="_w taskkill /f /im explorer.exe >/dev/null && _win_start explorer.exe"; X_SHOW="taskkill /f /im explorer.exe, then start explorer.exe"; INTENT="restart-app"; SVC_NAME="File Explorer"; return 0
  elif [[ "$i" =~ ^(force${S})?(kill|close|quit|exit|end|stop)${S}(the${S})?((process|program|app|application)${S})?([a-z0-9_.+ -]+)$ ]] && n="${BASH_REMATCH[6]}" && [[ ! "$i" =~ (window|workspace|shutdown|timer|service|tab) ]]; then
    w=""; [[ "$i" =~ (force|-9|frozen|not${S}responding|hung) ]] && w=" /F"
    KILL_NAME="$n"; CMD="_w taskkill$w /IM $(_win_exe "$n")"; X_SHOW="taskkill$w /IM $(_win_exe "$n")"; INTENT="kill"; return 0
  elif [[ "$i" =~ ^(open|launch|start|run)${S}(the${S}|my${S})?(.+)${S}settings$|^(open${S})?settings$ ]]; then
    m="${BASH_REMATCH[3]}"; n=$(_win_settings_page "$m") || n=""
    CMD="_win_start ms-settings:$n"; X_SHOW="start ms-settings:$n"; INTENT="x"; _X 'Opens %s.' "$(_t 'Settings')${m:+ ($m)}"; return 0
  elif [[ "$i" =~ ^(open|launch|start|run)${S}(the${S}|my${S})?(downloads|documents|desktop|pictures|music|videos|home${S}folder|home)(${S}folder)?$ ]]; then
    m="${BASH_REMATCH[3]}"; case "$m" in home*) w="$HOME" ;; *) w="$HOME/${m^}" ;; esac
    CMD="_w explorer.exe $(_q "$(_winpath "$w")")"; X_SHOW="explorer.exe $(_winpath "$w")"; INTENT="x"; _X 'Opens %s.' "$(_human_path "$w")"; return 0
  elif [[ "$i" =~ ^(open|launch|start|run)${S}(the${S}|my${S})?(file${S}explorer|explorer|files|task${S}manager|control${S}panel|calculator|calc|notepad|paint|command${S}prompt|cmd|powershell|terminal|chrome|google${S}chrome|edge|microsoft${S}edge|firefox|spotify|discord|steam|word|excel|powerpoint|outlook|teams|vs${S}code|vscode|snipping${S}tool)$ ]]; then
    m="${BASH_REMATCH[3]}"
    case "$m" in
      file\ explorer|explorer|files) w=explorer.exe ;; task\ manager) w=taskmgr.exe ;; control\ panel) w=control.exe ;;
      calculator|calc) w=calc.exe ;; notepad) w=notepad.exe ;; paint) w=mspaint.exe ;; command\ prompt|cmd) w=cmd.exe ;;
      powershell) w=powershell.exe ;; terminal) w=wt.exe ;; chrome|google\ chrome) w=chrome ;; edge|microsoft\ edge) w=msedge ;;
      word) w=winword ;; excel) w=excel ;; powerpoint) w=powerpnt ;; vs\ code|vscode) w=code ;; snipping\ tool) w=snippingtool.exe ;;
      spotify) w=spotify: ;; discord) w=discord: ;; steam) w=steam: ;; teams) w=msteams: ;; outlook) w=outlook ;; *) w="$m" ;;
    esac
    CMD="_win_start $(_q "$w")"; X_SHOW="start $w"; INTENT="x"; _X 'Opens %s.' "$m"; return 0
  # sound, screen, clipboard
  elif [[ "$i" =~ ^(un)?mute(${S}(the${S}|my${S})?(sound|volume|audio|speakers?|computer))?$ ]]; then
    CMD="_win_volume mute"; X_SHOW="powershell SendKeys [char]173  (the mute key)"; INTENT="x"
    if [[ -n "${BASH_REMATCH[1]}" ]]; then _X 'Unmutes the sound.'; else _X 'Mutes the sound.'; fi; return 0
  elif [[ "$i" =~ (volume|sound)(${S}to)?${S}([0-9]{1,3})([[:space:]]*%|${S}percent)?$ ]]; then
    m="${BASH_REMATCH[3]}"; (( m > 100 )) && m=100
    CMD="_win_volume set $m"; X_SHOW="powershell SendKeys: volume down 50 times, then up $(( m / 2 ))"; INTENT="x"; _X 'Sets the volume to %s.' "$m%"; return 0
  elif [[ "$i" =~ ^((turn|crank)${S}(the${S})?(volume|sound|it)${S}up|(raise|increase|louder)(${S}the)?(${S}(volume|sound))?|(volume|sound)${S}up|make${S}it${S}louder|louder)$ ]]; then
    CMD="_win_volume up"; X_SHOW="powershell SendKeys [char]175 ×5  (volume up key)"; INTENT="x"; _X 'Turns the volume up.'; return 0
  elif [[ "$i" =~ ^((turn)${S}(the${S})?(volume|sound|it)${S}down|(lower|decrease|reduce|quieter)(${S}the)?(${S}(volume|sound))?|(volume|sound)${S}down|make${S}it${S}quieter|quieter)$ ]]; then
    CMD="_win_volume down"; X_SHOW="powershell SendKeys [char]174 ×5  (volume down key)"; INTENT="x"; _X 'Turns the volume down.'; return 0
  elif [[ "$i" =~ brightness(${S}to)?${S}([0-9]{1,3})([[:space:]]*%|${S}percent)?$ ]]; then
    m="${BASH_REMATCH[2]}"; (( m > 100 )) && m=100
    CMD="_win_brightness set $m"; X_SHOW="powershell WmiMonitorBrightnessMethods.WmiSetBrightness($m)"; INTENT="x"; _X 'Sets the screen brightness to %s.' "$m%"; return 0
  elif [[ "$i" =~ ^((increase|raise|turn${S}up)(${S}the)?${S}brightness|brightness${S}up|(make${S}(the${S})?screen${S})?brighter)$ ]]; then
    CMD="_win_brightness up"; X_SHOW="powershell WmiSetBrightness (+10)"; INTENT="x"; _X 'Makes the screen brighter.'; return 0
  elif [[ "$i" =~ ^((decrease|lower|reduce|turn${S}down|dim)(${S}the)?${S}(brightness|screen)|brightness${S}down|(make${S}(the${S})?screen${S})?(dimmer|darker))$ ]]; then
    CMD="_win_brightness down"; X_SHOW="powershell WmiSetBrightness (-10)"; INTENT="x"; _X 'Makes the screen dimmer.'; return 0
  elif [[ "$i" =~ screen${O:-[[:space:]]*}shot${S}(of${S})?(an${S}|a${S}|the${S})?(area|region|selection|part) ]]; then
    CMD="_win_start ms-screenclip:"; X_SHOW="start ms-screenclip:"; INTENT="x"; _X 'Opens the snipping tool: drag over part of the screen, and it is copied to the clipboard.'; return 0
  elif [[ "$i" =~ ^(take${S}(a${S})?|grab${S}(a${S})?|make${S}a${S})?screen[[:space:]]*shot$|^(capture|take${S}a${S}picture${S}of)${S}(my${S}|the${S})?screen$ ]]; then
    CMD="_win_screenshot"; X_SHOW="powershell Graphics.CopyFromScreen → ~/Pictures/Screenshot-….png"; INTENT="x"
    _X 'Takes a screenshot and saves it in %s.' "$(_human_path "$HOME/Pictures")"; return 0
  elif [[ "$INPUT" =~ ^[Cc]opy${S}(the${S}(text|contents)${S}(of|in)${S})?(.+)${S}to${S}(the${S}|my${S})?clipboard$ ]]; then
    w=$(_path "${BASH_REMATCH[4]}"); [[ -f "$w" ]] || return 1
    CMD="_w clip < $(_q "$w")"; X_SHOW="clip < $(_q "$w")"; INTENT="x"; _X 'Copies the text in %s, ready to paste.' "${w##*/}"; return 0
  elif [[ "$i" =~ ^(what.?s|show(${S}me)?|paste)${S}(in${S})?(on${S})?(my${S}|the${S})?clipboard$ ]]; then
    CMD="_ps Get-Clipboard"; X_SHOW="powershell Get-Clipboard"; INTENT="x"; _X 'Shows what you last copied.'; return 0
  elif [[ "$i" =~ ^(empty|clear|clean)${S}(the${S}|my${S})?(trash|recycle${S}bin|bin)$ ]]; then
    CMD="_ps 'Clear-RecycleBin -Force'"; X_SHOW="powershell Clear-RecycleBin -Force"; INTENT="x-delete"; IS_DESTRUCTIVE=true; _X 'Empties the trash for good.'; return 0
  elif [[ "$i" =~ ^(turn${S}(on|off)|enable|disable|switch${S}to|use|go)${S}(the${S})?(dark|light)${S}(mode|theme)$|^(dark|light)${S}(mode|theme)(${S}(on|off))?$ ]]; then
    m=on; [[ "$i" =~ light ]] && m=off; [[ "$i" =~ (^|${S})(off|disable)($|${S}) ]] && { [[ "$m" == on ]] && m=off || m=on; }
    CMD="_win_dark $m"; X_SHOW="powershell Set-ItemProperty …\\Themes\\Personalize AppsUseLightTheme $([[ $m == on ]] && echo 0 || echo 1)"; INTENT="x"
    if [[ "$m" == on ]]; then _X 'Switches to dark mode.'; else _X 'Switches to light mode.'; fi; return 0
  elif [[ "$i" =~ night${S}light ]]; then
    CMD="_win_start ms-settings:nightlight"; X_SHOW="start ms-settings:nightlight"; INTENT="x"; _X 'Opens %s.' "$(_t 'Settings') (night light)"; return 0
  elif [[ "$INPUT" =~ ^(set|change|make)${S}(my${S}|the${S})?(wallpaper|background|desktop${S}background)${S}(to|as)${S}(.+)$ ]]; then
    w=$(_path "${BASH_REMATCH[5]}"); [[ "$w" == /* ]] || w="$PWD/$w"
    CMD="_win_wallpaper $(_q "$w")"; X_SHOW="powershell SystemParametersInfo(SPI_SETDESKWALLPAPER, $(_winpath "$w"))"; INTENT="x"; _X 'Sets %s as your wallpaper.' "${w##*/}"; return 0
  elif [[ "$i" =~ ^(burn|flash|write)${S}.*(iso|img|usb)|bootable${S}usb ]]; then
    _win_burn; return 0
  fi
  return 1
}

# an ISO onto a USB stick: on Windows, Rufus does it
_win_burn() {
  CMD="winget install --id Rufus.Rufus -e --accept-package-agreements --accept-source-agreements"; INTENT="x-install"
  _X 'e writes ISOs to USB drives only on Linux. On Windows, Rufus does it: this installs Rufus.'
}

# a Linux-only command picked for a Windows request: say so instead of failing
_windows_guard() {
  local first
  # Git Bash has no sudo, so a command that needs it is a Linux one
  [[ " $CMD" == *" sudo "* || " $CMD" == *" doas "* || " $CMD" == *" run0 "* ]] && X_SHOW="systemctl"
  [[ "$CMD $X_SHOW" == *" /sys/"* || "$CMD $X_SHOW" == *" /proc/"* || "$X_SHOW" == /sys/* || "$X_SHOW" == /proc/* ]] && X_SHOW="systemctl"
  for first in "${CMD%% *}" "${X_SHOW%% *}"; do
  case "$first" in
    ps|top|htop|bluetoothctl|rfkill|hostnamectl|timedatectl|localectl|mount|umount|modprobe|dmesg|update-grub|grub-mkconfig|useradd|usermod|chsh|fwupdmgr|hyprctl|swaymsg|wmctrl|grim|hyprpicker|hyprlock|swaylock|gsettings|plasma-apply-colorscheme|_e_workspace|_e_binds|_e_monitors|systemctl|journalctl|loginctl|nmcli|free|lscpu|ip|ss|lsblk|lsusb|lspci|sensors|xdg-open|wpctl|pactl|amixer|brightnessctl|notify-send|pacman|apt-get|dnf|zypper|nix-env|flatpak|distrobox|_e_mem|_e_cpu|_e_temp|_e_ports|_e_ifaces|_e_usb|_e_disk_health|_e_brightness|_e_volume|_e_screenshot|_e_online|_e_burn|_e_timer_never)
      echo -e "  ${CR}e:${C0} $(_t "e doesn't do this on Windows yet.")"
      echo -e "  ${CD}$(_t 'Run %s for examples.' "${C0}e help${CD}")${C0}"
      exit 1 ;;
  esac
  done
}
