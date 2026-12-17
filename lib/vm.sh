#!/usr/bin/env bash
# e-ultra/lib/vm.sh: run an ISO in a virtual machine, and start or delete one.
#
# On Linux a VM is QEMU with UEFI (OVMF), using KVM when the computer has it.
# Each VM is a folder in ~/VMs named after its ISO, with its disk (only as big
# as what's written to it), its own UEFI settings and QEMU's log.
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
  out="${out#-}"; out="${out%-}"
  echo "${out:-vm}"
}

# memory in MB: half the computer's, at most 4 GB
_e_vm_mem() {
  local f="${E_PROC_MEMINFO:-/proc/meminfo}" k v _r mb=0
  if [[ -r "$f" ]]; then
    while read -r k v _r; do
      [[ "$k" == MemTotal: && "$v" =~ ^[0-9]+$ ]] && { mb=$(( v / 2048 )); break; }
    done < "$f"
  fi
  (( mb > 0 )) || mb=2048
  (( mb <= 4096 )) || mb=4096
  echo "$mb"
}

# half the CPU cores, at least 1 and at most 4
_e_vm_cpus() {
  local n
  n=$(nproc 2>/dev/null) || n=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || n=2
  [[ "$n" =~ ^[0-9]+$ ]] || n=2
  n=$(( n / 2 ))
  (( n >= 1 )) || n=1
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

# _e_vm_firmware [VARS_FILE]: "CODE|VARS", the UEFI firmware and its blank
# settings. With VARS_FILE (a VM's own settings), the firmware they were made from.
_e_vm_firmware() {
  local vars="${1:-}" r="${E_FW_ROOT:-}" q pre pair want="" first=""
  local -a pairs=(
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
    [[ -n "$q" ]] && pairs+=("$pre/share/qemu/edk2-x86_64-code.fd|$pre/share/qemu/edk2-i386-vars.fd")
  fi
  [[ -n "$vars" && -f "$vars" ]] && want=$(_e_vm_bytes "$vars")
  for pair in "${pairs[@]}"; do
    [[ -f "${pair%|*}" && -f "${pair#*|}" ]] || continue
    [[ -n "$first" ]] || first="$pair"
    if [[ -z "$want" || "$(_e_vm_bytes "${pair#*|}")" == "$want" ]]; then echo "$pair"; return 0; fi
  done
  [[ -n "$first" ]] || return 1
  echo "$first"
}

# QEMU splits its options on commas: a comma in a file name is written twice
_e_vm_qe() { printf '%s' "${1//,/,,}"; }

# _e_vm_qemu_args NAME [ISO]: QEMU's arguments, one per line
_e_vm_qemu_args() {
  local name="$1" iso="${2:-}" d fw
  d="$(_e_vm_dir)/$name"
  fw=$(_e_vm_firmware "$d/efivars.fd") || return 1
  local -a a=(-name "$name" -machine q35)
  if _e_vm_kvm; then a+=(-accel kvm -cpu host); else a+=(-accel tcg -cpu max); fi
  a+=(-m "$(_e_vm_mem)" -smp "$(_e_vm_cpus)"
      -drive "if=pflash,format=raw,readonly=on,file=$(_e_vm_qe "${fw%|*}")"
      -drive "if=pflash,format=raw,file=$(_e_vm_qe "$d/efivars.fd")"
      -drive "file=$(_e_vm_qe "$d/disk.qcow2"),if=none,id=disk,format=qcow2" -device "nvme,drive=disk,serial=e-vm"
      -device qemu-xhci -device usb-tablet -nic user)
  [[ -z "$iso" ]] || a+=(-drive "file=$(_e_vm_qe "$iso"),media=cdrom,readonly=on")
  printf '%s\n' "${a[@]}"
}

# a word as the shell needs it, with commas and = left readable
_e_vm_word() {
  if [[ "$1" =~ ^[A-Za-z0-9_./:=,@%+-]+$ ]]; then printf '%s' "$1"
  else printf "'%s'" "${1//\'/\'\\\'\'}"; fi
}

# the QEMU command line, to show before it runs
_e_vm_show() {
  local s="qemu-system-x86_64" x
  while IFS= read -r x; do s+=" $(_e_vm_word "$x")"; done < <(_e_vm_qemu_args "$@")
  echo "$s"
}

# is everything a VM needs here?
_e_vm_need() {
  command -v "${E_VM_QEMU:-qemu-system-x86_64}" &>/dev/null && command -v qemu-img &>/dev/null && _e_vm_firmware >/dev/null
}

# the packages with QEMU, qemu-img, a window to show the VM in, and OVMF
_e_vm_pkgs() {
  case "${E_PKG_MGR:-}" in
    pacman)      echo "qemu-desktop edk2-ovmf" ;;
    apt)         echo "qemu-system-x86 qemu-system-gui qemu-utils ovmf" ;;
    dnf)         echo "qemu-kvm qemu-img qemu-ui-gtk edk2-ovmf" ;;
    zypper)      echo "qemu-x86 qemu-tools qemu-ui-gtk qemu-ovmf-x86_64" ;;
    xbps)        echo "qemu edk2-ovmf" ;;
    apk)         echo "qemu-system-x86_64 qemu-img qemu-ui-gtk ovmf" ;;
    nix|nix-env) echo "qemu" ;;
    *)           return 1 ;;
  esac
}

# _e_vm_launch NAME [ISO]: starts QEMU on its own and checks it's still running a moment later
_e_vm_launch() {
  local name="$1" iso="${2:-}" d log pid l q="${E_VM_QEMU:-qemu-system-x86_64}"
  local -a args
  d="$(_e_vm_dir)/$name"; log="$d/qemu.log"
  mapfile -t args < <(_e_vm_qemu_args "$name" "$iso")
  (( ${#args[@]} )) || return 1
  if command -v setsid &>/dev/null; then setsid "$q" "${args[@]}" > "$log" 2>&1 < /dev/null &
  else nohup "$q" "${args[@]}" > "$log" 2>&1 < /dev/null &
  fi
  pid=$!
  sleep "${E_VM_WAIT:-2}"
  if ! kill -0 "$pid" 2>/dev/null; then
    echo -e "  ${CR}$(_t "The VM didn't start:")${C0}"
    while IFS= read -r l; do echo "    $l"; done < <(tail -n 5 "$log")
    return 1
  fi
  _t 'The %s VM is running in its own window. Start it again later with: %s' "$name" "e start the $name vm"; echo
}

# _e_vm_run ISO: makes the VM the first time (disk and UEFI settings), then starts it from the ISO
_e_vm_run() {
  local iso="$1" name d fw
  name=$(_e_vm_name "$iso"); d="$(_e_vm_dir)/$name"
  mkdir -p "$d" || return 1
  if [[ ! -f "$d/disk.qcow2" ]]; then qemu-img create -f qcow2 "$d/disk.qcow2" 30G >/dev/null || return 1; fi
  if [[ ! -f "$d/efivars.fd" ]]; then
    fw=$(_e_vm_firmware) || return 1
    cp "${fw#*|}" "$d/efivars.fd" || return 1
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

# _ev_vm ISO: "run ISO in a vm" (sets CMD and the rest for e)
_ev_vm() {
  local iso name pkgs inst mb
  _e_iso_path "$1"; iso="$_E_ISO"
  name=$(_e_vm_name "$iso")
  if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    echo -e "  ${CR}e:${C0} $(_t "A VM needs a screen to show on, and there isn't one here.")"; exit 1
  fi
  _e_vm_kvm_hint
  if ! _e_vm_need; then
    pkgs=$(_e_vm_pkgs) || { echo -e "  ${CR}e:${C0} $(_t "e can't install QEMU on this system. Install QEMU and OVMF, then try again.")"; exit 1; }
    inst=$(_pkg install "$pkgs")
    CMD="$inst && _e_vm_run $(_q "$iso")"
    X_SHOW="$inst && e run $(_human_path "$iso") in a vm"
    INTENT="x-install"; IS_DESTRUCTIVE=true
    _X 'Installs QEMU to run virtual machines, then runs %s in one.' "${iso##*/}"
    return 0
  fi
  mb=$(_e_vm_mem)
  CMD="_e_vm_run $(_q "$iso")"
  X_SHOW=$(_e_vm_show "$name" "$iso")
  INTENT="x-vm"
  _X 'Runs %s in a virtual machine: %s. The VM keeps what you install on it.' "${iso##*/}" "$(_t '%s memory, %s CPU cores, 30 GB disk' "$(_e_vm_gb "$mb") GB" "$(_e_vm_cpus)")"
}
