#!/usr/bin/env bash
# e-ultra/lib/vm.sh: run an ISO in a virtual machine, and start or delete one.
#
# On Linux a VM is QEMU with UEFI (OVMF), using KVM when the computer has it.
# Each VM is a folder in ~/VMs named after its ISO, with its disk (only as big
# as what's written to it), its own UEFI settings and QEMU's log.
# On Windows a VM is VirtualBox's, in the same folder.
# A Windows ISO gets what Windows 11 checks for: TPM 2.0 (swtpm), UEFI with
# Secure Boot, 4 GB memory, 2 CPU cores and a 64 GB disk.
# e loads this file when a request is about a VM (lib/everyday.sh).
# shellcheck disable=SC2034  # CMD, INTENT, X_SHOW and IS_DESTRUCTIVE are read by e

_e_vm_dir() { echo "$HOME/VMs"; }

# "Fedora Workstation 41.iso" -> Fedora-Workstation-41
_e_vm_name() {
  local n="${1##*/}" out="" c i dash=0
  n="${n%.[iI][sS][oO]}"
  for (( i = 0; i < ${#n}; i++ )); do
    c="${n:i:1}"
    if [[ "$c" == [A-Za-z0-9._-] ]]; then out+="$c"; dash=0
    elif (( ! dash )); then out+="-"; dash=1; fi
  done
  # no dot or dash at either end: ".." is no folder name, ".x" is a hidden
  # one, and Windows drops a dot at the end of one
  while [[ "$out" == [.-]* ]]; do out="${out:1}"; done
  while [[ "$out" == *[.-] ]]; do out="${out%?}"; done
  echo "${out:-vm}"
}

# _e_vm_mem [win]: memory in MB, half the computer's and at most 4 GB.
# Windows gets 4 GB when the computer has 6 GB or more.
_e_vm_mem() {
  local f="${E_PROC_MEMINFO:-/proc/meminfo}" k v _r mb=0
  if [[ -r "$f" ]]; then
    while read -r k v _r; do
      [[ "$k" == MemTotal: && "$v" =~ ^[0-9]+$ ]] && { mb=$(( v / 2048 )); break; }
    done < "$f"
  fi
  if [[ "${1:-}" == win ]] && (( mb == 0 || mb >= 3072 )); then mb=4096; fi
  (( mb > 0 )) || mb=2048
  (( mb <= 4096 )) || mb=4096
  echo "$mb"
}

# _e_vm_cpus [win]: half the CPU cores, at least 1 (2 for Windows) and at most 4
_e_vm_cpus() {
  local n
  n=$(nproc 2>/dev/null) || n=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || n=2
  [[ "$n" =~ ^[0-9]+$ ]] || n=2
  n=$(( n / 2 ))
  (( n >= 1 )) || n=1
  if [[ "${1:-}" == win ]] && (( n < 2 )); then n=2; fi
  (( n <= 4 )) || n=4
  echo "$n"
}

# 4096 -> 4, 1464 -> 1.4
_e_vm_gb() {
  local t=$(( $1 * 10 / 1024 ))
  if (( t % 10 )); then echo "$(( t / 10 )).$(( t % 10 ))"; else echo "$(( t / 10 ))"; fi
}

_e_vm_kvm() { local k="${E_DEV_KVM:-/dev/kvm}"; [[ -r "$k" && -w "$k" ]]; }

_e_vm_bytes() { local s; s=$(stat -c %s -- "$1" 2>/dev/null) || s=$(wc -c < "$1"); echo "${s//[[:space:]]/}"; }

# _e_vm_qcow2 FILE: is it a qcow2 file? (it starts with QFI and byte 0xfb)
_e_vm_qcow2() { [[ "$(od -An -tx1 -N4 -- "$1" 2>/dev/null | tr -d ' \n')" == 514649fb ]]; }

# _e_vm_fwsize FILE: how big firmware settings are once loaded. A qcow2 file
# says so in its header (8 bytes at byte 24); any other is as big as the file
_e_vm_fwsize() {
  if _e_vm_qcow2 "$1"; then
    od -An -tu1 -j24 -N8 -- "$1" | awk '{ for (i = 1; i <= NF; i++) n = n * 256 + $i } END { printf "%.0f\n", n }'
  else _e_vm_bytes "$1"; fi
}

# _e_vm_firmware [VARS_FILE] [win]: "CODE|VARS", the UEFI firmware and its blank
# settings. With VARS_FILE (a VM's own settings), the firmware they were made from.
# For Windows, firmware with Secure Boot when there is some.
_e_vm_firmware() {
  local vars="${1:-}" r="${E_FW_ROOT:-}" q pre pair want="" first=""
  local -a pairs=() sb=(
    "$r/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd|$r/usr/share/edk2/x64/OVMF_VARS.4m.fd"
    "$r/usr/share/OVMF/OVMF_CODE_4M.secboot.fd|$r/usr/share/OVMF/OVMF_VARS_4M.ms.fd"
    "$r/usr/share/edk2/ovmf/OVMF_CODE.secboot.fd|$r/usr/share/edk2/ovmf/OVMF_VARS.secboot.fd"
    "$r/usr/share/qemu/ovmf-x86_64-smm-ms-code.bin|$r/usr/share/qemu/ovmf-x86_64-smm-ms-vars.bin"
    "$r/usr/share/edk2-ovmf/x64/OVMF_CODE.secboot.fd|$r/usr/share/edk2-ovmf/x64/OVMF_VARS.fd"
    "$r/usr/share/OVMF/OVMF_CODE.secboot.fd|$r/usr/share/OVMF/OVMF_VARS.ms.fd"
    "$r/usr/share/qemu/edk2-x86_64-secure-code.fd|$r/usr/share/qemu/edk2-i386-vars.fd"
  ) plain=(
    "$r/usr/share/edk2/x64/OVMF_CODE.4m.fd|$r/usr/share/edk2/x64/OVMF_VARS.4m.fd"
    "$r/usr/share/OVMF/OVMF_CODE_4M.fd|$r/usr/share/OVMF/OVMF_VARS_4M.fd"
    "$r/usr/share/edk2/ovmf/OVMF_CODE.fd|$r/usr/share/edk2/ovmf/OVMF_VARS.fd"
    "$r/usr/share/qemu/ovmf-x86_64-code.bin|$r/usr/share/qemu/ovmf-x86_64-vars.bin"
    "$r/usr/share/edk2-ovmf/x64/OVMF_CODE.fd|$r/usr/share/edk2-ovmf/x64/OVMF_VARS.fd"
    "$r/usr/share/OVMF/OVMF_CODE.fd|$r/usr/share/OVMF/OVMF_VARS.fd"
    "$r/usr/share/qemu/edk2-x86_64-code.fd|$r/usr/share/qemu/edk2-i386-vars.fd"
  )
  # Nix and Homebrew keep it next to QEMU itself
  if q=$(command -v "${E_VM_QEMU:-qemu-system-x86_64}" 2>/dev/null); then
    q=$(readlink -f "$q" 2>/dev/null || echo "$q")
    pre="${q%/*}"; pre="${pre%/*}"
    if [[ -n "$q" ]]; then
      sb+=("$pre/share/qemu/edk2-x86_64-secure-code.fd|$pre/share/qemu/edk2-i386-vars.fd")
      plain+=("$pre/share/qemu/edk2-x86_64-code.fd|$pre/share/qemu/edk2-i386-vars.fd")
    fi
  fi
  # anywhere else: QEMU's own list of the firmware installed (each file in
  # qemu/firmware says where one is and what it can do)
  local - j f code nv fe; set +f   # e matches with globbing off
  local -a dsb=() dplain=()
  local rx='"executable"[[:space:]]*:[[:space:]]*[{][^}]*"filename"[[:space:]]*:[[:space:]]*"([^"]+)"'
  local rv='"nvram-template"[[:space:]]*:[[:space:]]*[{][^}]*"filename"[[:space:]]*:[[:space:]]*"([^"]+)"'
  local rf='"features"[[:space:]]*:[[:space:]]*[[]([^]]*)[]]'
  for f in "$r"/usr/share/qemu/firmware/*.json "$r"/etc/qemu/firmware/*.json; do
    [[ -f "$f" ]] && j=$(tr -d '\n\r\t' < "$f" 2>/dev/null) || continue
    [[ "$j" == *'"uefi"'* && "$j" == *'"x86_64"'* && "$j" =~ $rx ]] || continue
    code="$r${BASH_REMATCH[1]}"
    [[ "$j" =~ $rv ]] || continue
    nv="$r${BASH_REMATCH[1]}"; fe=""
    [[ "$j" =~ $rf ]] && fe="${BASH_REMATCH[1]}"
    # Secure Boot firmware only by a name e starts with SMM (see _e_vm_fw_secure)
    if [[ "$fe" == *'"requires-smm"'* ]]; then _e_vm_fw_secure "$code" && dsb+=("$code|$nv")
    elif [[ "$fe" != *'"secure-boot"'* ]]; then dplain+=("$code|$nv"); fi
  done
  if [[ "${2:-}" == win ]]; then pairs=("${sb[@]}" "${dsb[@]}" "${plain[@]}" "${dplain[@]}"); else pairs=("${plain[@]}" "${dplain[@]}"); fi
  [[ -n "$vars" && -f "$vars" ]] && want=$(_e_vm_bytes "$vars")
  for pair in "${pairs[@]}"; do
    [[ -f "${pair%|*}" && -f "${pair#*|}" ]] || continue
    [[ -n "$first" ]] || first="$pair"
    if [[ -z "$want" || "$(_e_vm_fwsize "${pair#*|}")" == "$want" ]]; then echo "$pair"; return 0; fi
  done
  [[ -n "$first" ]] || return 1
  echo "$first"
}

# _e_vm_fw_secure CODE: is it firmware with Secure Boot? (it needs QEMU's SMM)
_e_vm_fw_secure() { case "${1##*/}" in *secboot*|*secure*|*-smm-*) return 0 ;; esac; return 1; }

# _e_vm_win_iso ISO: is it a Windows ISO? By its name, or by its disc label:
# Microsoft's have X64FRE in it, like CCCOMA_X64FRE_EN-US_DV9
_e_vm_win_iso() {
  local b="${1##*/}" label=""
  case "${b,,}" in win1[01]*|*windows*|*x64fre*) return 0 ;; esac
  [[ -f "$1" && -r "$1" ]] || return 1
  # the volume label: 32 bytes at 32808 (sector 16, byte 40)
  label=$(dd if="$1" bs=8 skip=4101 count=4 2>/dev/null | tr -d '\0') || label=""
  [[ "${label^^}" == *X64FRE* ]]
}

# _e_vm_is_win NAME [ISO]: a Windows VM has a TPM folder; a new one, a Windows ISO
_e_vm_is_win() { [[ -d "$(_e_vm_dir)/$1/tpm" ]] || { [[ -n "${2:-}" ]] && _e_vm_win_iso "$2"; }; }

# _e_vm_tpm_sock NAME: where QEMU talks to the VM's TPM. A socket's path can't
# be longer than 107 bytes, so a long one goes in the runtime folder instead.
_e_vm_tpm_sock() {
  local LC_ALL=C s rt="${XDG_RUNTIME_DIR:-}" h _r
  s="$(_e_vm_dir)/$1/tpm/sock"
  if (( ${#s} > 107 )) && [[ -d "$rt" && -w "$rt" ]]; then
    read -r h _r < <(printf '%s' "$1" | cksum)
    s="$rt/e-vm-$h.sock"
  fi
  echo "$s"
}

# _e_vm_tpm_args NAME: swtpm's arguments, one per line. It goes in the
# background and stops when QEMU does.
_e_vm_tpm_args() {
  local t
  t="$(_e_vm_dir)/$1/tpm"
  printf '%s\n' socket --tpm2 --tpmstate "dir=$t" --ctrl "type=unixio,path=$(_e_vm_tpm_sock "$1")" --terminate --daemon --pid "file=$t/swtpm.pid"
}

# _e_vm_tpm_start NAME: starts the VM's TPM, unless it's running already
_e_vm_tpm_start() {
  local t sock p="" i
  local -a args
  t="$(_e_vm_dir)/$1/tpm"; sock=$(_e_vm_tpm_sock "$1")
  [[ -r "$t/swtpm.pid" ]] && p=$(<"$t/swtpm.pid")
  p="${p//[[:space:]]/}"
  if [[ "$p" =~ ^[0-9]+$ ]] && kill -0 "$p" 2>/dev/null && [[ ! -r "/proc/$p/comm" || "$(<"/proc/$p/comm")" == swtpm* ]]; then
    return 0
  fi
  rm -f "$sock"
  mapfile -t args < <(_e_vm_tpm_args "$1")
  "${E_VM_SWTPM:-swtpm}" "${args[@]}" > "$t/swtpm.log" 2>&1 < /dev/null 3>&- || return 1
  for (( i = 0; i < 30; i++ )); do
    [[ -e "$sock" ]] && return 0
    sleep 0.1
  done
  return 1
}

# sound for the VM, with no microphone: QEMU's arguments for PipeWire or
# PulseAudio when QEMU has the driver and the sound server is running.
# Nothing when there's neither, or _E_VM_MUTE is set (sound that failed).
_e_vm_audio() {
  local have drv="" rt="${XDG_RUNTIME_DIR:-/run/user/$EUID}"
  [[ -z "${_E_VM_MUTE:-}" ]] || return 0
  have=$("${E_VM_QEMU:-qemu-system-x86_64}" -audiodev help 2>/dev/null) || return 0
  have=" ${have//$'\n'/ } "
  if [[ "$have" == *" pipewire "* && -e "$rt/pipewire-0" ]]; then drv=pipewire
  elif [[ "$have" == *" pa "* && ( -e "$rt/pulse/native" || -n "${PULSE_SERVER:-}" ) ]]; then drv=pa
  fi
  [[ -n "$drv" ]] || return 0
  printf '%s\n' -audiodev "$drv,id=snd0" -device ich9-intel-hda -device hda-output,audiodev=snd0
}

# QEMU splits its options on commas: a comma in a file name is written twice
_e_vm_qe() { printf '%s' "${1//,/,,}"; }

# _e_vm_qemu_args NAME [ISO]: QEMU's arguments, one per line
_e_vm_qemu_args() {
  local name="$1" iso="${2:-}" d fw kind="" ff=raw
  local -a snd=()
  d="$(_e_vm_dir)/$name"
  if _e_vm_is_win "$name" "$iso"; then kind=win; fi
  fw=$(_e_vm_firmware "$d/efivars.fd" "$kind") || return 1
  # newer firmware builds (Fedora's) come as qcow2; QEMU needs to be told
  _e_vm_qcow2 "${fw%|*}" && ff=qcow2
  mapfile -t snd < <(_e_vm_audio)
  local -a a=(-name "$name")
  # Secure Boot firmware runs its settings in SMM, where nothing else can write them
  if [[ -n "$kind" ]] && _e_vm_fw_secure "${fw%|*}"; then
    a+=(-machine "q35,smm=on" -global "driver=cfi.pflash01,property=secure,value=on")
  else a+=(-machine q35); fi
  if ! _e_vm_kvm; then a+=(-accel tcg -cpu max)
  # Windows runs better when the CPU says it's a VM (Hyper-V's way)
  elif [[ -n "$kind" ]]; then a+=(-accel kvm -cpu "host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_time")
  else a+=(-accel kvm -cpu host); fi
  a+=(-m "$(_e_vm_mem "$kind")" -smp "$(_e_vm_cpus "$kind")"
      -drive "if=pflash,format=$ff,readonly=on,file=$(_e_vm_qe "${fw%|*}")"
      -drive "if=pflash,format=raw,file=$(_e_vm_qe "$d/efivars.fd")"
      -drive "file=$(_e_vm_qe "$d/disk.qcow2"),if=none,id=disk,format=qcow2" -device "nvme,drive=disk,serial=e-vm"
      -device qemu-xhci -device usb-tablet -nic user "${snd[@]}")
  # Windows: a TPM 2.0, and the clock in local time as Windows keeps it
  [[ -z "$kind" ]] || a+=(-chardev "socket,id=chrtpm,path=$(_e_vm_qe "$(_e_vm_tpm_sock "$name")")"
      -tpmdev "emulator,id=tpm0,chardev=chrtpm" -device "tpm-crb,tpmdev=tpm0" -rtc base=localtime)
  [[ -z "$iso" ]] || a+=(-drive "file=$(_e_vm_qe "$iso"),media=cdrom,readonly=on")
  printf '%s\n' "${a[@]}"
}

# a word as the shell needs it, with commas and = left readable
_e_vm_word() {
  if [[ "$1" =~ ^[A-Za-z0-9_./:=,@%+-]+$ ]]; then printf '%s' "$1"
  else printf "'%s'" "${1//\'/\'\\\'\'}"; fi
}

# _e_vm_show NAME [ISO]: the command line, to show before it runs
_e_vm_show() {
  local s="qemu-system-x86_64" x t=""
  if _e_vm_is_win "$@"; then
    t="swtpm"
    while IFS= read -r x; do t+=" $(_e_vm_word "$x")"; done < <(_e_vm_tpm_args "$1")
    t+=" && "
  fi
  while IFS= read -r x; do s+=" $(_e_vm_word "$x")"; done < <(_e_vm_qemu_args "$@")
  echo "$t$s"
}

# _e_vm_size KIND NAME: what the VM gets, in words
_e_vm_size() {
  local kind="$1" gb cpus fw
  gb=$(_e_vm_gb "$(_e_vm_mem "$kind")"); cpus=$(_e_vm_cpus "$kind")
  if [[ -z "$kind" ]]; then _t '%s GB memory, %s CPU cores, 30 GB disk' "$gb" "$cpus"; return; fi
  if $_E_WIN || { fw=$(_e_vm_firmware "$(_e_vm_dir)/$2/efivars.fd" win) && _e_vm_fw_secure "${fw%|*}"; }; then
    _t '%s GB memory, %s CPU cores, 64 GB disk, TPM and Secure Boot' "$gb" "$cpus"
  else
    _t '%s GB memory, %s CPU cores, 64 GB disk and a TPM' "$gb" "$cpus"
  fi
}

# _e_vm_need [win]: is everything a VM needs here? Windows needs swtpm for its TPM.
_e_vm_need() {
  command -v "${E_VM_QEMU:-qemu-system-x86_64}" &>/dev/null && command -v qemu-img &>/dev/null && _e_vm_firmware >/dev/null || return 1
  [[ "${1:-}" != win ]] || command -v "${E_VM_SWTPM:-swtpm}" &>/dev/null
}

# _e_vm_pkgs [win]: the packages with QEMU, qemu-img, a window to show the VM
# in, and OVMF (with Secure Boot); swtpm for Windows
_e_vm_pkgs() {
  local p
  case "${E_PKG_MGR:-}" in
    pacman)      p="qemu-desktop edk2-ovmf" ;;
    apt)         p="qemu-system-x86 qemu-system-gui qemu-utils ovmf" ;;
    dnf)         p="qemu-kvm qemu-img qemu-ui-gtk edk2-ovmf" ;;
    zypper)      p="qemu-x86 qemu-tools qemu-ui-gtk qemu-ovmf-x86_64" ;;
    xbps)        p="qemu edk2-ovmf" ;;
    apk)         p="qemu-system-x86_64 qemu-img qemu-ui-gtk ovmf" ;;
    nix|nix-env) p="qemu" ;;
    *)           return 1 ;;
  esac
  [[ "${1:-}" != win ]] || p+=" swtpm"
  echo "$p"
}

# ── Windows: VirtualBox ──────────────────────────────────────────────────────
# VBoxManage's path: VirtualBox doesn't put itself on PATH
_e_vbox() {
  local p
  p=$(command -v VBoxManage 2>/dev/null || command -v VBoxManage.exe 2>/dev/null) && { echo "$p"; return 0; }
  if [[ -n "${VBOX_MSI_INSTALL_PATH:-}" ]]; then
    p="${VBOX_MSI_INSTALL_PATH%\\}\\VBoxManage.exe"
    command -v cygpath &>/dev/null && p=$(cygpath -u "$p")
    [[ -f "$p" ]] && { echo "$p"; return 0; }
  fi
  p="/c/Program Files/Oracle/VirtualBox/VBoxManage.exe"
  [[ -f "$p" ]] || return 1
  echo "$p"
}
_e_vbox_line() { local s="" x; for x in "$@"; do s+="${s:+ }$(_e_vm_word "$x")"; done; echo "$s"; }
# _e_vbox_steps NAME [ISO|-] [win]: VBoxManage's arguments for each step, one step a
# line. A new VM is made first. "-" empties the CD drive instead of putting an ISO in.
# A Windows VM gets TPM 2.0, Secure Boot on (Microsoft's keys) and 64 GB.
_e_vbox_steps() {
  local name="$1" iso="${2:-}" kind="${3:-}" d vdi os=Linux_64 gfx=vmsvga size=30720
  local -a tpm=()
  d="$(_e_vm_dir)/$name"; vdi="$d/$name.vdi"
  if [[ "$kind" == win ]]; then os=Windows11_64; gfx=vboxsvga; size=65536; tpm=(--tpm-type 2.0); fi
  if [[ ! -f "$d/$name.vbox" ]]; then
    _e_vbox_line createvm --name "$name" --ostype "$os" --basefolder "$(_winpath "$(_e_vm_dir)")" --register
    _e_vbox_line modifyvm "$name" --memory "$(_e_vm_mem "$kind")" --cpus "$(_e_vm_cpus "$kind")" --firmware efi "${tpm[@]}" --graphicscontroller "$gfx" --vram 128 --nic1 nat --mouse usbtablet --usbohci on \
      --audio-driver default --audio-controller hda --audio-enabled on --audio-out on --audio-in off
    if [[ "$kind" == win ]]; then
      _e_vbox_line modifynvram "$name" inituefivarstore
      _e_vbox_line modifynvram "$name" enrollmssignatures
      _e_vbox_line modifynvram "$name" enrollorclpk
    fi
    _e_vbox_line createmedium disk --filename "$(_winpath "$vdi")" --size "$size"
    _e_vbox_line storagectl "$name" --name SATA --add sata --controller IntelAhci --portcount 2
    _e_vbox_line storageattach "$name" --storagectl SATA --port 0 --device 0 --type hdd --medium "$(_winpath "$vdi")"
  fi
  if [[ "$iso" == - ]]; then _e_vbox_line storageattach "$name" --storagectl SATA --port 1 --device 0 --type dvddrive --medium emptydrive
  elif [[ -n "$iso" ]]; then _e_vbox_line storageattach "$name" --storagectl SATA --port 1 --device 0 --type dvddrive --medium "$(_winpath "$iso")"
  fi
  _e_vbox_line startvm "$name"
}
_e_vbox_show() {
  local s="" l
  while IFS= read -r l; do s+="${s:+ && }VBoxManage $l"; done < <(_e_vbox_steps "$@")
  echo "$s"
}
# _e_vbox_do NAME [ISO|-] [win]: runs the steps
_e_vbox_do() {
  local vbox l
  local -a steps
  vbox=$(_e_vbox) || return 1
  mkdir -p "$(_e_vm_dir)" || return 1
  mapfile -t steps < <(_e_vbox_steps "$@")
  for l in "${steps[@]}"; do eval "\"\$vbox\" $l" || return 1; done
  echo "  $(_t 'The %s VM is running in its own window. Start it again later with: %s' "$1" "e start the $1 vm")"
  if [[ "${3:-}" == win && -n "${2:-}" && "$2" != - ]]; then _e_vm_win_hint; fi
}

# Windows waits a few seconds for a key before it starts from the ISO
_e_vm_win_hint() { echo -e "  ${CD}$(_t 'To install Windows, click the VM window and press a key when it says "Press any key to boot from CD or DVD".')${C0}"; }

# _e_vm_running NAME: the VM's QEMU from an earlier start is still running
_e_vm_running() {
  local p s
  p=$(cat "$(_e_vm_dir)/$1/qemu.pid" 2>/dev/null) || return 1
  [[ "$p" =~ ^[0-9]+$ ]] && kill -0 "$p" 2>/dev/null || return 1
  if [[ -d "/proc/$p" ]]; then
    # a process that ended but wasn't collected yet (a zombie) isn't running,
    # and a process number used again after a restart is some other program
    s=$(cat "/proc/$p/stat" 2>/dev/null) || return 1
    s="${s##*) }"; [[ "${s%% *}" != Z ]] || return 1
    s=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null) || return 1
    [[ "$s" == *qemu*" -name $1 "* ]]
  else
    [[ "$(ps -o comm= -p "$p" 2>/dev/null)" == *qemu* ]]
  fi
}

# _e_vm_launch NAME [ISO]: starts QEMU on its own and checks it's still running a moment later
_e_vm_launch() {
  local name="$1" iso="${2:-}" d log pid l q="${E_VM_QEMU:-qemu-system-x86_64}"
  local -a args
  d="$(_e_vm_dir)/$name"; log="$d/qemu.log"
  # its disk is in use: a second QEMU would only fail on it
  if _e_vm_running "$name"; then echo "  $(_t 'The %s VM is already running.' "$name")"; return 0; fi
  mapfile -t args < <(_e_vm_qemu_args "$name" "$iso")
  (( ${#args[@]} )) || return 1
  # a Windows VM's TPM starts first
  if [[ -d "$d/tpm" ]] && ! _e_vm_tpm_start "$name"; then
    echo -e "  ${CR}$(_t "The VM didn't start:")${C0}"
    while IFS= read -r l; do echo "    $l"; done < <(tail -n 5 "$d/tpm/swtpm.log" 2>/dev/null)
    return 1
  fi
  # e's fd 3 (its terminal) stays with e: a pipe from e ends when e does
  if command -v setsid &>/dev/null; then setsid "$q" "${args[@]}" > "$log" 2>&1 < /dev/null 3>&- &
  else nohup "$q" "${args[@]}" > "$log" 2>&1 < /dev/null 3>&- &
  fi
  pid=$!
  sleep "${E_VM_WAIT:-2}"
  if ! kill -0 "$pid" 2>/dev/null; then
    # sound that won't start shouldn't stop the VM: start it again without
    if [[ -z "${_E_VM_MUTE:-}" && "$(<"$log")" == *audiodev* ]]; then
      _E_VM_MUTE=1 _e_vm_launch "$@"; return
    fi
    echo -e "  ${CR}$(_t "The VM didn't start:")${C0}"
    while IFS= read -r l; do echo "    $l"; done < <(tail -n 5 "$log")
    return 1
  fi
  echo "$pid" > "$d/qemu.pid"
  echo "  $(_t 'The %s VM is running in its own window. Start it again later with: %s' "$name" "e start the $name vm")"
  if [[ -d "$d/tpm" && -n "$iso" ]]; then _e_vm_win_hint; fi
}

# _e_vm_run ISO: makes the VM the first time (disk and UEFI settings, and a
# TPM for Windows), then starts it from the ISO
_e_vm_run() {
  local iso="$1" name d fw kind="" size=30G
  name=$(_e_vm_name "$iso"); d="$(_e_vm_dir)/$name"
  if _e_vm_win_iso "$iso"; then kind=win; size=64G; fi
  if $_E_WIN; then _e_vbox_do "$name" "$iso" "$kind"; return; fi
  mkdir -p "$d" || return 1
  if [[ -n "$kind" ]]; then mkdir -p "$d/tpm" || return 1; fi
  if [[ ! -f "$d/disk.qcow2" ]]; then qemu-img create -f qcow2 "$d/disk.qcow2" "$size" >/dev/null || return 1; fi
  if [[ ! -f "$d/efivars.fd" ]]; then
    fw=$(_e_vm_firmware "" "$kind") || return 1
    # a VM's own settings are always raw: a qcow2 template is turned into one
    if _e_vm_qcow2 "${fw#*|}"; then qemu-img convert -f qcow2 -O raw "${fw#*|}" "$d/efivars.fd" || return 1
    else cp "${fw#*|}" "$d/efivars.fd" || return 1; fi
  fi
  _e_vm_launch "$name" "$iso"
}

# one line when the VM can't use KVM, and how to fix it
_e_vm_kvm_hint() {
  _e_vm_kvm && return 0
  if [[ -e "${E_DEV_KVM:-/dev/kvm}" ]]; then
    echo -e "  ${CY}$(_t "You can't use KVM yet, so the VM will be slow. To fix it: %s, then log out and back in." "sudo usermod -aG kvm ${USER:-$(id -un)}")${C0}"
  else
    echo -e "  ${CY}$(_t "KVM is off, so the VM will be slow. Turn on virtualization (Intel VT-x or AMD-V) in the computer's firmware settings.")${C0}"
  fi
}

# the VMs in ~/VMs, one name per line
_e_vm_list() {
  local -; set +f   # e matches with globbing off
  local d
  for d in "$(_e_vm_dir)"/*/; do
    d="${d%/}"
    if [[ -f "$d/disk.qcow2" || -f "$d/${d##*/}.vbox" ]]; then echo "${d##*/}"; fi
  done
  return 0
}

# _e_vm_has WORDS: there's a VM the words name (its name, or every word in it)
_e_vm_has() {
  local v w ok
  while IFS= read -r v; do
    [[ "${v,,}" == "${1,,}" ]] && return 0
    ok=1
    for w in $1; do [[ "${v,,}" == *"${w,,}"* ]] || { ok=0; break; }; done
    (( ok )) && return 0
  done < <(_e_vm_list)
  return 1
}

# _e_vm_pick WORDS VERB: sets _E_VM to the VM the words name: the one with that
# name, else the only one whose name has every word. No words: the only VM.
# More than one: a menu. VERB is for the example when e can't ask.
_e_vm_pick() {
  local words="$1" verb="$2" v w n ok all="" list=""
  local -a vms=() hits=()
  mapfile -t vms < <(_e_vm_list)
  if (( ${#vms[@]} == 0 )); then
    echo -e "  ${CR}e:${C0} $(_t 'You have no VMs yet. Make one with: e run linux.iso in a vm')"; exit 1
  fi
  for v in "${vms[@]}"; do all+="${all:+, }$v"; done
  if [[ -z "$words" ]]; then hits=("${vms[@]}")
  else
    for v in "${vms[@]}"; do [[ "${v,,}" == "${words,,}" ]] && { _E_VM="$v"; return 0; }; done
    for v in "${vms[@]}"; do
      ok=1
      for w in $words; do [[ "${v,,}" == *"${w,,}"* ]] || { ok=0; break; }; done
      if (( ok )); then hits+=("$v"); fi
    done
  fi
  if (( ${#hits[@]} == 0 )); then
    echo -e "  ${CR}e:${C0} $(_t "There's no VM called %s. Your VMs: %s" "$words" "$all")"; exit 1
  fi
  if (( ${#hits[@]} == 1 )); then _E_VM="${hits[0]}"; return 0; fi
  if $DRY_RUN; then
    for v in "${hits[@]}"; do list+="${list:+, }$v"; done
    echo -e "  ${CY}$(_t 'More than one VM matches: %s. Say which one, like: %s' "$list" "e $verb the ${hits[0]} vm")${C0}"; exit 1
  fi
  n=$(helper_box "e: VM" "$(_t 'Which VM?')" "${hits[@]}")
  (( n > 0 )) || { echo "   $(_t 'Cancelled. Nothing was changed.')"; exit 0; }
  _E_VM="${hits[n-1]}"
}

# _e_vm_start NAME: starts a VM again, without its ISO
_e_vm_start() { if $_E_WIN; then _e_vbox_do "$1" -; else _e_vm_launch "$1"; fi; }

# _e_vm_delete NAME
_e_vm_delete() {
  local vbox
  if _e_vm_running "$1"; then
    echo -e "  ${CR}e:${C0} $(_t 'The %s VM is running. Close its window, then delete it.' "$1")"; return 1
  fi
  if $_E_WIN && [[ -f "$(_e_vm_dir)/$1/$1.vbox" ]] && vbox=$(_e_vbox); then
    "$vbox" unregistervm "$1" --delete || return 1
  fi
  rm -rf -- "$(_e_vm_dir)/${1:?}" || return 1
  echo "  $(_t 'Deleted the %s VM.' "$1")"
}

# _ev_vm_ready [win]: before a VM starts, a screen to show it on, and a word about KVM.
# Status 1 when QEMU, its firmware or swtpm has to be installed first (_E_VM_INST is how).
_ev_vm_ready() {
  local pkgs
  if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    echo -e "  ${CR}e:${C0} $(_t "A VM needs a screen to show on, and there isn't one here.")"; exit 1
  fi
  _e_vm_kvm_hint
  _e_vm_need "${1:-}" && return 0
  pkgs=$(_e_vm_pkgs "${1:-}") || { echo -e "  ${CR}e:${C0} $(_t "e can't install QEMU on this system. Install QEMU and OVMF, then try again.")"; exit 1; }
  _E_VM_INST=$(_pkg install "$pkgs")
  return 1
}

# Windows: status 1 when VirtualBox has to be installed first, and CMD is set to
# install it and then run THEN (SAY is the sentence that does it later)
_ev_vbox_ready() {
  local say="$1" then="$2" wg
  _e_vbox >/dev/null && return 0
  _win_need_winget >/dev/null || { CMD="_win_need_winget"; INTENT="x"; return 1; }
  wg="winget install --id Oracle.VirtualBox -e --accept-package-agreements --accept-source-agreements"
  CMD="$wg && $then"; X_SHOW="$wg && $say"
  INTENT="x-install"; IS_DESTRUCTIVE=true
  _X 'Installs VirtualBox to run virtual machines, then does this: %s' "$say"
  return 1
}

# _ev_vm_start WORDS: "start the WORDS vm"
_ev_vm_start() {
  local name kind=""
  _e_vm_pick "$1" start; name="$_E_VM"
  if $_E_WIN; then
    _ev_vbox_ready "e start the $name vm" "_e_vm_start $(_q "$name")" || return 0
    CMD="_e_vm_start $(_q "$name")"; X_SHOW=$(_e_vbox_show "$name" -); INTENT="x-vm"
    _X 'Starts the %s virtual machine again, without the ISO.' "$name"
    return 0
  fi
  if [[ -d "$(_e_vm_dir)/$name/tpm" ]]; then kind=win; fi
  if ! _ev_vm_ready "$kind"; then
    CMD="$_E_VM_INST && _e_vm_start $(_q "$name")"
    X_SHOW="$_E_VM_INST && e start the $name vm"
    INTENT="x-install"; IS_DESTRUCTIVE=true
    _X 'Installs QEMU to run virtual machines, then starts the %s VM.' "$name"
    return 0
  fi
  CMD="_e_vm_start $(_q "$name")"
  X_SHOW=$(_e_vm_show "$name")
  INTENT="x-vm"
  _X 'Starts the %s virtual machine again, without the ISO.' "$name"
}

# _ev_vm_delete WORDS: "delete the WORDS vm". It always asks first.
_ev_vm_delete() {
  local name size="" _r
  _e_vm_pick "$1" delete; name="$_E_VM"
  read -r size _r < <(du -sh -- "$(_e_vm_dir)/$name" 2>/dev/null) || true
  CMD="_e_vm_delete $(_q "$name")"
  X_SHOW="rm -r $(_human_path "$(_e_vm_dir)/$name")"
  if $_E_WIN && [[ -f "$(_e_vm_dir)/$name/$name.vbox" ]]; then X_SHOW="VBoxManage unregistervm $name --delete && $X_SHOW"; fi
  INTENT="x-vm-delete"; IS_DESTRUCTIVE=true
  _X 'Deletes the %s virtual machine and its disk (%s). Whatever is installed in it is gone for good.' "$name" "${size:-?}"
}

# _ev_try [ISO]: "try ISO": run it in a virtual machine, or put it on a USB stick?
# No ISO named: the newest one in Downloads or this folder.
_ev_try() {
  local iso="" f n ask q1 q2
  if [[ -z "$1" ]]; then
    while IFS= read -r f; do [[ "${f,,}" == *.iso ]] && { iso="$f"; break; }; done < <(_e_iso_files)
    [[ -n "$iso" ]] || { echo -e "  ${CR}e:${C0} $(_t 'No ISO files in Downloads or this folder. Say which one, like: e try ~/linux.iso')"; exit 1; }
  else
    _e_iso_path "$1"; iso="$_E_ISO"
  fi
  ask=$(_t 'Run it in a virtual machine, or put it on a USB stick?')
  q1=$(_t 'Run it in a virtual machine'); q2=$(_t 'Put it on a USB stick to install it on a computer')
  if $DRY_RUN; then
    echo -e "  ${CL}${ask}${C0}"
    printf "   ${CG}→${C0} ${CB}%s${C0}\n     ${CD}%s${C0}\n" "e run $(_human_path "$iso") in a vm" "$q1" "e burn $(_human_path "$iso") to usb" "$q2"
    echo -e "\n  ${CD}$(_t 'Dry run: nothing was changed.')${C0}"
    exit 0
  fi
  n=$(helper_box "e: ${iso##*/}" "$ask" "$q1" "$q2")
  case "$n" in
    1) _ev_vm "$iso" ;;
    2) if $_E_WIN; then _win_burn; else _ev_burn "$iso" usb; fi ;;
    *) echo "   $(_t 'Cancelled. Nothing was changed.')"; exit 0 ;;
  esac
}

# _ev_vm ISO: "run ISO in a vm" (sets CMD and the rest for e)
_ev_vm() {
  local iso name kind=""
  _e_iso_path "$1"; iso="$_E_ISO"
  name=$(_e_vm_name "$iso")
  if _e_vm_win_iso "$iso"; then kind=win; fi
  if $_E_WIN; then
    _ev_vbox_ready "e run $(_human_path "$iso") in a vm" "_e_vm_run $(_q "$iso")" || return 0
    CMD="_e_vm_run $(_q "$iso")"; X_SHOW=$(_e_vbox_show "$name" "$iso" "$kind"); INTENT="x-vm"
    _X 'Runs %s in a virtual machine: %s. The VM keeps what you install on it.' "${iso##*/}" "$(_e_vm_size "$kind" "$name")"
    return 0
  fi
  if ! _ev_vm_ready "$kind"; then
    CMD="$_E_VM_INST && _e_vm_run $(_q "$iso")"
    X_SHOW="$_E_VM_INST && e run $(_human_path "$iso") in a vm"
    INTENT="x-install"; IS_DESTRUCTIVE=true
    _X 'Installs QEMU to run virtual machines, then runs %s in one.' "${iso##*/}"
    return 0
  fi
  CMD="_e_vm_run $(_q "$iso")"
  X_SHOW=$(_e_vm_show "$name" "$iso")
  INTENT="x-vm"
  _X 'Runs %s in a virtual machine: %s. The VM keeps what you install on it.' "${iso##*/}" "$(_e_vm_size "$kind" "$name")"
}
