#!/bin/bash
# Tests of usb-kvm-watchdog on a fake sysfs and a fake kernel log, through the script's own hooks
# (USBWD_SYSFS, USBWD_KLOG, USBWD_STATE, USBWD_LOG). Nothing real is read or written: every sysfs path is a
# fake tree under the work folder, PATH puts stand-ins for dmesg and modprobe first, and the E cases, which
# let the script reset, write their unbind and bind into that fake tree. Refuses to run as root.
#
#   test-watchdog.sh <script> <work folder, must not exist yet>
#
# One line a case, PASS or FAIL with what it counted, then the totals. The kernel lines are the real ones of
# 2026-12-07 (the hub's attach at 22:51 UTC, the controller's death seven seconds later, the rebind by hand).

set -u
[ $# = 2 ] || { echo "usage: test-watchdog.sh <script> <new work folder>" >&2; exit 2; }
[ "$(id -u)" != 0 ] || { echo "refusing to run as root" >&2; exit 2; }
S=$(readlink -f "$1")
[ -x "$S" ] || { echo "not executable: $S" >&2; exit 2; }
[ -e "$2" ] && { echo "work folder exists: $2" >&2; exit 2; }
mkdir -p "$2" || exit 2
W=$(readlink -f "$2")
case $W in /sys | /sys/* | /usr/* | /etc/*) echo "refusing work folder $W" >&2; exit 2 ;; esac

PCI=0000:00:14.0
mkdir -p "$W/bin"
printf '#!/bin/sh\ncat "$USBWD_KLOG"\n' > "$W/bin/dmesg"
printf '#!/bin/sh\nexit 0\n' > "$W/bin/modprobe"
chmod +x "$W/bin/dmesg" "$W/bin/modprobe"
export PATH="$W/bin:$PATH"

BOOT='[    1.122000] xhci_hcd 0000:00:14.0: xHCI Host Controller
[    1.122054] xhci_hcd 0000:00:14.0: new USB bus registered, assigned bus number 3
[    1.122159] xhci_hcd 0000:00:14.0: xHCI Host Controller
[    1.122210] xhci_hcd 0000:00:14.0: new USB bus registered, assigned bus number 4'
ATTACH='[372049.287911] usb 3-3: new high-speed USB device number 86 using xhci_hcd
[372049.413524] usb 3-3: New USB device found, idVendor=05e3, idProduct=0610, bcdDevice= 6.63
[372049.413530] usb 3-3: Product: USB2.1 Hub
[372049.414660] hub 3-3:1.0: USB hub found
[372049.414940] hub 3-3:1.0: 4 ports detected
[372049.715253] usb 3-3.1: new full-speed USB device number 87 using xhci_hcd
[372049.815115] usb 3-3.1: New USB device found, idVendor=067b, idProduct=2586, bcdDevice= 0.00
[372049.818696] hub 3-3.1:1.0: USB hub found
[372049.818897] hub 3-3.1:1.0: 4 ports detected
[372049.909058] usb 3-3.3: new full-speed USB device number 88 using xhci_hcd
[372050.012705] usb 3-3.3: New USB device found, idVendor=0b05, idProduct=1ace, bcdDevice= 7.08
[372050.032807] DMAR: DRHD: handling fault status reg 2
[372050.032839] DMAR: [DMA Read NO_PASID] Request device [00:14.0] fault addr 0xff938000 [fault reason 0x06] PTE Read access is not set
[372050.137274] hid-generic 0003:0B05:1ACE.0350: input,hidraw7: USB HID v1.11 Keyboard on usb-0000:00:14.0-3.3/input0'
DEATH='[372056.275194] xhci_hcd 0000:00:14.0: xHCI host not responding to stop endpoint command
[372056.275222] xhci_hcd 0000:00:14.0: xHCI host controller not responding, assume dead
[372056.275308] xhci_hcd 0000:00:14.0: HC died; cleaning up
[372056.275394] usb 3-1: USB disconnect, device number 2
[372056.275892] usb 3-3.1-port2: couldn'"'"'t allocate usb_device
[372056.297530] usb 3-2: USB disconnect, device number 3
[372056.298420] usb 3-3: USB disconnect, device number 86
[372056.298424] usb 3-3.1: USB disconnect, device number 87
[372056.298577] usb 3-3.3: USB disconnect, device number 88
[372056.383506] usb 3-6: USB disconnect, device number 6
[372056.384193] usb 3-8: USB disconnect, device number 9
[372056.626823] usb 3-10: USB disconnect, device number 13'
HUBGONE='[372060.298420] usb 3-3: USB disconnect, device number 86
[372060.298424] usb 3-3.1: USB disconnect, device number 87
[372060.298577] usb 3-3.3: USB disconnect, device number 88'
REBIND='[372434.843763] xhci_hcd 0000:00:14.0: remove, state 4
[372434.843768] usb usb4: USB disconnect, device number 1
[372434.844020] xhci_hcd 0000:00:14.0: USB bus 4 deregistered
[372434.844072] usb usb3: USB disconnect, device number 1
[372434.845544] xhci_hcd 0000:00:14.0: USB bus 3 deregistered
[372437.866071] xhci_hcd 0000:00:14.0: xHCI Host Controller
[372437.866298] xhci_hcd 0000:00:14.0: new USB bus registered, assigned bus number 3
[372437.868596] xhci_hcd 0000:00:14.0: xHCI Host Controller
[372437.868713] xhci_hcd 0000:00:14.0: new USB bus registered, assigned bus number 4'
FAILENUM='[372051.100000] usb 3-3-port4: unable to enumerate USB device'

PASSED=0
FAILED=0

# A fresh case folder with a fake tree: controller 0000:00:14.0 bound to xhci_hcd, root hub usb3, the switch's
# hub at 3-3 and the laptop's keyboard at 3-8, no block device.
mkcase() {
  local d=$W/$1 c
  c=$d/sys/devices/pci0000:00/$PCI
  mkdir -p "$c/usb3/3-3" "$c/usb3/3-8" "$d/sys/bus/usb/devices" "$d/sys/bus/pci/devices" \
    "$d/sys/bus/pci/drivers/xhci_hcd" "$d/sys/block" || exit 2
  echo 1 > "$c/usb3/3-3/bNumInterfaces"
  echo 100 > "$c/usb3/3-8/urbnum"
  ln -s "../../../devices/pci0000:00/$PCI/usb3/3-3" "$d/sys/bus/usb/devices/3-3"
  ln -s "../../../devices/pci0000:00/$PCI/usb3/3-8" "$d/sys/bus/usb/devices/3-8"
  ln -s "../../../devices/pci0000:00/$PCI" "$d/sys/bus/pci/devices/$PCI"
  ln -s "../../../../devices/pci0000:00/$PCI" "$d/sys/bus/pci/drivers/xhci_hcd/$PCI"
  ln -s ../../../bus/pci/drivers/xhci_hcd "$c/driver"
  : > "$d/sys/bus/pci/drivers/xhci_hcd/unbind"
  : > "$d/sys/bus/pci/drivers/xhci_hcd/bind"
  : > "$d/klog"
  CASE=$d
}

# Runs the script under test with the case's hooks.
wd() {
  USBWD_SYSFS=$CASE/sys USBWD_KLOG=$CASE/klog USBWD_STATE=$CASE/state USBWD_LOG=$CASE/log \
    USBWD_WATCH_SECS=3 USBWD_STALL_SECS=2 USBWD_SETTLE_SECS=1 USBWD_RESET_WINDOW=600 USBWD_MAX_RESETS=2 \
    "$S" "$@"
}

n() { command grep -c -F -- "$2" "$1"; } # lines of $1 holding $2 (prints 0 on none)

# $1 = case name, $2 = 0 to pass; the rest describe what was counted.
verdict() {
  local name=$1 ok=$2
  shift 2
  if [ "$ok" = 0 ]; then
    PASSED=$((PASSED + 1))
    echo "PASS $name: $*"
  else
    FAILED=$((FAILED + 1))
    echo "FAIL $name: $*"
  fi
}

# Watches the hub with --check; after 1.2 s appends $2 to the log and takes the hub away.
hub_away() {
  local pid
  wd --check 3-3 > "$CASE/out" 2>&1 &
  pid=$!
  sleep 1.2
  printf '%s\n' "$1" >> "$CASE/klog"
  mv "$CASE/sys/bus/usb/devices/3-3" "$CASE/hub-gone"
  wait "$pid"
}

# udevadm monitor --kernel --property blocks for the given device names on bus 3, action $1
events() {
  local a=$1 d
  shift
  echo "monitor will print the received events for:"
  echo "KERNEL - the kernel uevent"
  echo
  for d in "$@"; do
    echo "KERNEL[372056.3] $a /devices/pci0000:00/$PCI/usb3/$d (usb)"
    echo "ACTION=$a"
    echo "DEVPATH=/devices/pci0000:00/$PCI/usb3/$d"
    echo "SUBSYSTEM=usb"
    echo "DEVTYPE=usb_device"
    [ "$d" = 3-3 ] && echo "PRODUCT=5e3/610/663" || echo "PRODUCT=1d6b/2/614"
    echo
  done
}

# A fake bind: reads each write to the case's bind file, appends the bind's kernel line to the log and brings
# the hub back, until it reads STOP.
binder() {
  local l f=$CASE/sys/bus/pci/drivers/xhci_hcd/bind
  while :; do
    read -r l < "$f" || continue
    [ "$l" = STOP ] && break
    echo "[372437.866298] xhci_hcd $l: new USB bus registered, assigned bus number 3" >> "$CASE/klog"
    echo "$l" >> "$CASE/binds"
    [ -L "$CASE/hub-gone" ] && mv "$CASE/hub-gone" "$CASE/sys/bus/usb/devices/3-3" # a dangling link here
  done
}

# --- A: the hub goes during a watch (check mode) ---

mkcase A1-hub-dies-with-controller
printf '%s\n' "$BOOT" "$ATTACH" > "$CASE/klog"
hub_away "$DEATH"
a=$(n "$CASE/out" "DEAD: ") b=$(n "$CASE/out" "check mode: not resetting") c=$(n "$CASE/out" "hub was removed")
verdict A1-hub-dies-with-controller "$([ "$a" = 1 ] && [ "$b" = 1 ] && [ "$c" = 0 ]; echo $?)" \
  "22:51 replay: DEAD=$a, reset decision (check mode: not resetting)=$b, 'hub was removed'=$c (want 1 1 0)"

mkcase A2-hub-leaves-live-controller
printf '%s\n' "$BOOT" "$ATTACH" > "$CASE/klog"
hub_away "$HUBGONE"
a=$(n "$CASE/out" "DEAD: ") b=$(n "$CASE/out" "check mode") c=$(n "$CASE/out" "hub was removed")
verdict A2-hub-leaves-live-controller "$([ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 1 ]; echo $?)" \
  "DEAD=$a, reset decisions=$b, 'hub was removed'=$c (want 0 0 1)"

mkcase A3-hub-leaves-after-old-death
printf '%s\n' "$BOOT" "$DEATH" "$REBIND" "$ATTACH" > "$CASE/klog"
hub_away "$HUBGONE"
a=$(n "$CASE/out" "DEAD: ") b=$(n "$CASE/out" "check mode") c=$(n "$CASE/out" "hub was removed")
verdict A3-hub-leaves-after-old-death "$([ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 1 ]; echo $?)" \
  "'HC died' before the latest bind: DEAD=$a, reset decisions=$b, 'hub was removed'=$c (want 0 0 1)"

# --- B: --controller-check, the check a removal starts (check mode) ---

ctrl_case() { # $1 name, $2 log, $3 DEAD lines wanted
  mkcase "$1"
  printf '%s\n' "$2" > "$CASE/klog"
  [ -n "${UNBIND:-}" ] && mv "$CASE/sys/devices/pci0000:00/$PCI/driver" "$CASE/driver-gone"
  wd --check --controller-check "$PCI" > "$CASE/out" 2>&1
  local rc=$? a b lines
  a=$(n "$CASE/out" "DEAD: ") b=$(n "$CASE/out" "check mode: not resetting") lines=$(wc -l < "$CASE/out")
  verdict "$1" "$([ "$a" = "$3" ] && [ "$b" = "$3" ] && [ "$lines" = $((2 * $3)) ]; echo $?)" \
    "DEAD=$a, reset decision=$b, output lines=$lines, exit=$rc (want $3 $3 $((2 * $3)))"
}
ctrl_case B1-controller-dead "$BOOT
$ATTACH
$DEATH" 1
ctrl_case B2-controller-live "$BOOT
$ATTACH
$HUBGONE" 0
ctrl_case B3-controller-old-death "$BOOT
$DEATH
$REBIND
$ATTACH" 0
ctrl_case B4-bind-line-left-the-log "$ATTACH
$DEATH" 1
UNBIND=1 ctrl_case B5-controller-unbound "$BOOT
$ATTACH
$DEATH" 0

# --- C: the dispatcher, fed udevadm's blocks (check mode); the pipe to cat ends when every child it started has ---

mkcase C1-removals-dead-controller
printf '%s\n' "$BOOT" "$ATTACH" "$DEATH" > "$CASE/klog"
events remove 3-1 3-2 3-3 3-6 3-8 > "$CASE/events"
wd --check --dispatch < "$CASE/events" 2>&1 | cat > "$CASE/out"
a=$(n "$CASE/out" "DEAD: ") b=$(n "$CASE/out" "check mode: not resetting")
verdict C1-removals-dead-controller "$([ "$a" = 5 ] && [ "$b" = 5 ]; echo $?)" \
  "5 removals with no watch running: DEAD=$a, reset decisions=$b (want 5 5: check mode resets none, so each sees it)"

mkcase C2-removals-live-controller
printf '%s\n' "$BOOT" "$ATTACH" "$HUBGONE" > "$CASE/klog"
events remove 3-3 > "$CASE/events"
wd --check --dispatch < "$CASE/events" 2>&1 | cat > "$CASE/out"
lines=$(wc -l < "$CASE/out")
verdict C2-removals-live-controller "$([ "$lines" = 0 ]; echo $?)" "the switch's hub removed, controller alive: output lines=$lines (want 0)"

mkcase C3-hub-added
printf '%s\n' "$BOOT" "$ATTACH" > "$CASE/klog"
events add 3-3 > "$CASE/events"
wd --check --dispatch < "$CASE/events" 2>&1 | cat > "$CASE/out"
a=$(n "$CASE/out" "3-3: healthy")
verdict C3-hub-added "$([ "$a" = 1 ]; echo $?)" "the hub's add starts a watch: healthy=$a (want 1)"

# --- D: the paths that were there before (check mode) ---

mkcase D1-healthy
printf '%s\n' "$BOOT" "$ATTACH" > "$CASE/klog"
wd --check 3-3 > "$CASE/out" 2>&1
a=$(n "$CASE/out" "healthy: ") b=$(n "$CASE/out" "DEAD")
verdict D1-healthy "$([ "$a" = 1 ] && [ "$b" = 0 ]; echo $?)" "healthy=$a, DEAD=$b (want 1 0)"

mkcase D2-failed-enumeration
printf '%s\n' "$BOOT" "$ATTACH" "$FAILENUM" > "$CASE/klog"
wd --check 3-3 > "$CASE/out" 2>&1
a=$(n "$CASE/out" "FAILED: the kernel gave up on 1 port(s)") b=$(n "$CASE/out" "check mode: not resetting")
verdict D2-failed-enumeration "$([ "$a" = 1 ] && [ "$b" = 1 ]; echo $?)" "FAILED=$a, reset decision=$b (want 1 1)"

mkcase D3-stall
printf '%s\n' "$BOOT" "$ATTACH" > "$CASE/klog"
f=$CASE/sys/devices/pci0000:00/$PCI/usb3/3-3/bNumInterfaces
mv "$f" "$CASE/bNumInterfaces.file" && mkfifo "$f"
wd --check 3-3 > "$CASE/out" 2>&1
true <> "$f" # releases a reader still blocked on the fifo, if the script left one
a=$(n "$CASE/out" "STALL: device lock held") b=$(n "$CASE/out" "check mode: not resetting")
verdict D3-stall "$([ "$a" = 1 ] && [ "$b" = 1 ]; echo $?)" "a lock that never comes free: STALL=$a, reset decision=$b (want 1 1)"

# --- E: resets, written into the fake tree only ---

mkcase E1-budget
printf '%s\n' "$BOOT" "$ATTACH" "$DEATH" > "$CASE/klog"
wd --controller-check "$PCI" > "$CASE/out" 2>&1
rc=$?
a=$(n "$CASE/out" "resetting controller $PCI") b=$(n "$CASE/out" "giving up") c=$(wc -l 2> /dev/null < "$CASE/state/resets" || echo 0)
u=$(cat "$CASE/sys/bus/pci/drivers/xhci_hcd/unbind")
verdict E1-budget "$([ "$a" = 2 ] && [ "$b" = 1 ] && [ "$c" = 2 ] && [ "$u" = "$PCI" ] && [ "$rc" = 1 ]; echo $?)" \
  "a death no bind clears: resets=$a, budget refusals=$b, budget file lines=$c, unbind got '$u', exit=$rc (want 2 1 2 $PCI 1)"

mkcase E2-burst-one-reset
printf '%s\n' "$BOOT" "$ATTACH" "$DEATH" > "$CASE/klog"
f=$CASE/sys/bus/pci/drivers/xhci_hcd/bind
mv "$f" "$CASE/bind.file" && mkfifo "$f"
binder &
bpid=$!
events remove 3-1 3-2 3-3 3-3.1 3-3.3 3-6 3-8 3-10 > "$CASE/events"
wd --dispatch < "$CASE/events" 2>&1 | cat > "$CASE/out"
echo STOP > "$f"
wait "$bpid"
a=$(n "$CASE/out" "resetting controller $PCI") b=$(n "$CASE/out" "DEAD: ") c=$(wc -l 2> /dev/null < "$CASE/binds" || echo 0)
d=$(n "$CASE/out" "alive 1s after the reset")
verdict E2-burst-one-reset "$([ "$a" = 1 ] && [ "$b" = 1 ] && [ "$c" = 1 ] && [ "$d" = 1 ]; echo $?)" \
  "8 removals of one death: resets=$a, DEAD=$b, binds=$c, alive after=$d (want 1 1 1 1)"

mkcase E3-hub-watch-resets-and-watches-again
printf '%s\n' "$BOOT" "$ATTACH" > "$CASE/klog"
f=$CASE/sys/bus/pci/drivers/xhci_hcd/bind
mv "$f" "$CASE/bind.file" && mkfifo "$f"
binder &
bpid=$!
wd 3-3 > "$CASE/out" 2>&1 &
pid=$!
sleep 1.2
printf '%s\n' "$DEATH" >> "$CASE/klog"
mv "$CASE/sys/bus/usb/devices/3-3" "$CASE/hub-gone"
wait "$pid"
rc=$?
echo STOP > "$f"
wait "$bpid"
a=$(n "$CASE/out" "resetting controller $PCI") b=$(n "$CASE/out" "3-3: healthy") c=$(n "$CASE/out" "hub was removed")
verdict E3-hub-watch-resets-and-watches-again "$([ "$a" = 1 ] && [ "$b" = 1 ] && [ "$c" = 0 ] && [ "$rc" = 0 ]; echo $?)" \
  "resets=$a, healthy after=$b, 'hub was removed'=$c, exit=$rc (want 1 1 0 0)"

echo "$PASSED passed, $FAILED failed ($S)"
[ "$FAILED" = 0 ]
