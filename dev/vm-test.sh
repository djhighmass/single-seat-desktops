#!/bin/bash
# A local QEMU/KVM stand-in for the phone's Linux Terminal VM, for what the Docker tests can't
# do: real systemd, seat and accounts, so desktops can actually be switched.
#
#   dev/vm-test.sh test [REF]    fresh VM with REF (default HEAD) installed, run the scenarios
#   dev/vm-test.sh start [REF]   the same, and leave it running
#   dev/vm-test.sh ssh USER [COMMAND]     (root, droid, alice, bob)
#   dev/vm-test.sh screenshot FILE.png
#   dev/vm-test.sh reboot
#   dev/vm-test.sh stop
#
# The first run builds a base image (some minutes): Debian, weston, the Terminal's files and the
# desktop's packages downloaded, not installed. It is rebuilt when build_base here changes. Needs qemu-system-x86, ovmf, qemu-utils, genisoimage, curl and python3, and /dev/kvm.
#
# Like the phone: Debian trixie, and the Terminal app's own weston units and droid login script
# (fetched from its source). Unlike it: x86, a virtio-gpu screen that never changes size,
# and switches are run over ssh, not typed into a Terminal tab.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/single-seat-desktops-vm"
PORT="${VM_PORT:-2299}"
IMAGES=https://cloud.debian.org/images/cloud/trixie/latest
IMAGE=debian-13-generic-amd64.qcow2
TERMINAL=https://android.googlesource.com/platform/packages/modules/Virtualization
TERMINAL_REV=52a278e3355aeffb1bd87e355a17a76a75d228a6
TERMINAL_FILES=(etc/profile.d/activate_display.sh usr/local/bin/enable_display
  usr/local/bin/weston_start etc/systemd/user/weston.service etc/systemd/user/weston.socket
  home/droid/.config/weston.ini)

vm_ssh() { # user [command]
  local user="$1"; shift
  ssh -q -i "$CACHE/key" -p "$PORT" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o BatchMode=yes -o ConnectTimeout=5 "$user@127.0.0.1" "$@"
}

# (the saved pid may be another program's by now, after a crash or power cut)
running() { [ -f "$CACHE/qemu.pid" ] && grep -qaF "$CACHE/qemu.pid" "/proc/$(cat "$CACHE/qemu.pid")/cmdline" 2>/dev/null; }

boot() { # disk [extra qemu arguments]
  local disk="$1"; shift
  ! running || { echo "the test VM is already running (dev/vm-test.sh stop)" >&2; exit 1; }
  # (UEFI: with the legacy BIOS the trixie image reboots at its boot menu)
  qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4096 -bios /usr/share/ovmf/OVMF.fd -display none -vga none \
    -device virtio-gpu-pci -drive "file=$disk,if=virtio" \
    -netdev "user,id=n,hostfwd=tcp:127.0.0.1:$PORT-:22" -device virtio-net-pci,netdev=n \
    -monitor "unix:$CACHE/monitor,server,nowait" -serial "file:$CACHE/console.log" \
    -pidfile "$CACHE/qemu.pid" -daemonize "$@"
  for _ in $(seq 120); do vm_ssh root true 2>/dev/null && return 0; sleep 2; done
  echo "the VM didn't answer; see $CACHE/console.log" >&2; exit 1
}

stop() { # fails if the VM had to be killed
  running || return 0
  vm_ssh root poweroff 2>/dev/null || true
  for _ in $(seq 60); do running || return 0; sleep 1; done
  kill "$(cat "$CACHE/qemu.pid")"
  while running; do sleep 1; done
  return 1
}

install_ref() { # ref
  vm_ssh root 'rm -rf /root/repo && mkdir /root/repo'
  git -C "$REPO" archive "$1" | vm_ssh root 'tar -x -C /root/repo'
  vm_ssh root 'cd /root/repo/install && ./10-install-wayfire-desktops.sh --host=droid --users=alice,bob' \
    > "$CACHE/install.log" 2>&1 || { tail -20 "$CACHE/install.log" >&2; exit 1; }
}

build_base() {
  [ -f "$(base_image)" ] && return 0
  mkdir -p "$CACHE/terminal"
  if [ ! -f "$CACHE/$IMAGE" ]; then
    curl -sSfL -o "$CACHE/$IMAGE.part" "$IMAGES/$IMAGE"
    curl -sSfL "$IMAGES/SHA512SUMS" | awk -v f="$IMAGE" -v p="$CACHE/$IMAGE.part" '$2 == f { print $1 "  " p }' |
      sha512sum -c --quiet
    mv "$CACHE/$IMAGE.part" "$CACHE/$IMAGE"
  fi
  local f
  for f in "${TERMINAL_FILES[@]}"; do
    mkdir -p "$CACHE/terminal/${f%/*}"
    curl -sSfL "$TERMINAL/+/$TERMINAL_REV/build/debian/cloud-init_config/root_files/$f?format=TEXT" |
      base64 -d > "$CACHE/terminal/$f"
  done
  [ -f "$CACHE/key" ] || ssh-keygen -q -t ed25519 -N '' -f "$CACHE/key"
  local key user uid=1000
  key="$(cat "$CACHE/key.pub")"
  {
    echo '#cloud-config'
    echo 'disable_root: false'
    echo 'users:'
    echo "  - {name: root, ssh_authorized_keys: ['$key']}"
    for user in droid alice bob; do   # droid must be 1000: the Terminal's login script assumes it
      echo "  - {name: $user, uid: $uid, shell: /bin/bash, ssh_authorized_keys: ['$key'], sudo: 'ALL=(ALL) NOPASSWD:ALL'}"
      uid=$((uid + 1))
    done
  } > "$CACHE/user-data"
  echo 'instance-id: single-seat-test' > "$CACHE/meta-data"
  genisoimage -quiet -output "$CACHE/seed.iso" -volid cidata -joliet -rock "$CACHE/user-data" "$CACHE/meta-data"

  echo "building the base image..."
  rm -f "$CACHE/building.qcow2"
  qemu-img create -q -f qcow2 -b "$CACHE/$IMAGE" -F qcow2 "$CACHE/building.qcow2" 16G
  boot "$CACHE/building.qcow2" -drive "file=$CACHE/seed.iso,if=virtio,format=raw,readonly=on"
  vm_ssh root 'cloud-init status --wait >/dev/null; apt-get update -qq &&
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq weston xwayland >/dev/null'
  tar -C "$CACHE/terminal" --owner=0 --group=0 -c etc usr | vm_ssh root 'tar -x -C / --no-overwrite-dir'
  vm_ssh root 'chmod 755 /usr/local/bin/enable_display /usr/local/bin/weston_start'
  vm_ssh droid 'mkdir -p ~/.config && cat > ~/.config/weston.ini' < "$CACHE/terminal/home/droid/.config/weston.ini"
  # downloaded only, so that each run is a fresh install and still a quick one
  vm_ssh root 'mkdir /root/repo'
  git -C "$REPO" archive HEAD install | vm_ssh root 'tar -x -C /root/repo'
  vm_ssh root 'DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --download-only \
    $(/root/repo/install/desktops/labwc/setup packages) >/dev/null'
  stop || { echo "the base VM didn't shut down cleanly; run this again" >&2; exit 1; }
  rm -f "$CACHE"/base*.qcow2
  mv "$CACHE/building.qcow2" "$(base_image)"
}

# named for what goes into it, so that a change here builds a new one
base_image() {
  local sum
  sum="$({ declare -f build_base; echo "$IMAGE $TERMINAL_REV ${TERMINAL_FILES[*]}"; } | sha256sum)"
  echo "$CACHE/base-${sum:0:12}.qcow2"
}

# reboot, and wait for the new boot to finish
reboot_vm() {
  local old new
  old="$(vm_ssh root cat /proc/sys/kernel/random/boot_id)"
  vm_ssh root reboot 2>/dev/null || true
  for _ in $(seq 90); do
    if new="$(vm_ssh root cat /proc/sys/kernel/random/boot_id 2>/dev/null)" && [ "$new" != "$old" ]; then
      vm_ssh root 'systemctl is-system-running --wait >/dev/null' || true
      return 0
    fi
    sleep 2
  done
  echo "the VM didn't come back" >&2; return 1
}

start() { # ref
  git -C "$REPO" rev-parse --verify -q "$1^{commit}" >/dev/null || { echo "no such ref: $1" >&2; exit 1; }
  build_base
  rm -f "$CACHE/run.qcow2"
  qemu-img create -q -f qcow2 -b "$(base_image)" -F qcow2 "$CACHE/run.qcow2"
  boot "$CACHE/run.qcow2"
  echo "installing $1..."
  install_ref "$1"
  reboot_vm
}

screenshot() { # file.png
  python3 - "$CACHE/monitor" "$(realpath -m "$1")" <<'EOF'
import os, socket, sys
monitor, png = sys.argv[1:]
s = socket.socket(socket.AF_UNIX)
s.settimeout(30)
s.connect(monitor)

def prompt():   # the monitor asks again once a command has finished
    got = b""
    while not got.endswith(b"(qemu) "):
        got += s.recv(4096) or sys.exit("the monitor closed")

prompt()
if os.path.exists(png):
    os.remove(png)
s.sendall(b'screendump "%s" -f png\n' % png.encode())
prompt()
if not os.path.exists(png):
    sys.exit("no screenshot was written")
EOF
}

case "${1:-}" in
  test) stop || true; trap 'stop || true' EXIT; start "${2:-HEAD}"
        rc=0; VM_TEST="$REPO/dev/vm-test.sh" bash "$REPO/dev/vm-scenarios.sh" || rc=$?
        if [ "$rc" != 0 ]; then
          vm_ssh root 'tail -n +1 /tmp/*.log; journalctl --no-pager' > "$CACHE/failure.log" 2>&1 || true
          echo "the VM's logs: $CACHE/failure.log" >&2
        fi
        exit "$rc" ;;
  start) stop || true; start "${2:-HEAD}" ;;
  ssh) shift; vm_ssh "$@" ;;
  screenshot) screenshot "${2:?usage: vm-test.sh screenshot FILE.png}" ;;
  reboot) reboot_vm ;;
  stop) stop || true ;;
  *) sed -n '2,/^set /{/^#/s/^# \{0,1\}//p}' "$0"; exit 1 ;;
esac
