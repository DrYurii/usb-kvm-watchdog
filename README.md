# usb-kvm-watchdog

Resets a Linux machine's xHCI USB host controller when the devices behind a USB KVM switch come back dead.

Switching a USB KVM switch to a Linux machine attaches its whole hub tree at once. Now and then that attach goes wrong, and the keyboard and mouse behind it stay dead until the USB controller is reset, by hand, with no keyboard. This watchdog notices and does the reset itself, usually within seconds of the attach.

## What it catches

- A stall: every transfer through the hub times out and the kernel's hub worker sits in 5-second timeouts for minutes. It shows as the hub's device lock held for more than `USBWD_STALL_SECS` (8 s) within `USBWD_WATCH_SECS` (15 s) of the attach.
- A failed enumeration: the kernel gives up on a port behind the hub and logs "unable to enumerate USB device" after the hub's latest attach.
- A dead controller: the kernel logs "xHCI host controller not responding, assume dead" and "HC died; cleaning up", and every device on that controller goes, a laptop's built-in keyboard included where it sits on the same controller. sysfs does not show it (the controller stays bound to xhci_hcd and its root hubs stay registered, empty), so it is read from the kernel log: an "HC died" for the controller's PCI address after the latest "new USB bus registered" for it. It is checked when the hub disappears during a watch, whenever any USB device is removed, and once at start.

When the hub leaves and its controller is alive, the switch went to another machine, and nothing is done.

## The reset

The controller is unbound from xhci_hcd and bound again (`/sys/bus/pci/drivers/xhci_hcd/unbind`, then `bind`, with its PCI address). Before it, a snapshot of the devices and ports behind the hub, the kernel log's tail, a usbmon sample and the controller's xhci debugfs state are saved under `/var/log/usb-kvm-watchdog/`, the last ten kept. Guards:

- at most `USBWD_MAX_RESETS` (2) automatic resets per `USBWD_RESET_WINDOW` (600 s); past that it stops and says to run `--reset-now` by hand;
- no reset while a mounted filesystem sits on a disk behind the controller (`USBWD_FORCE=1` overrides);
- one reset per controller death, however many removals report it.

## Install

As root, from a clone:

```
install -m 0755 usb-kvm-watchdog /usr/local/sbin/usb-kvm-watchdog
install -m 0644 usb-kvm-watchdog.service /etc/systemd/system/usb-kvm-watchdog.service
systemctl daemon-reload
systemctl enable --now usb-kvm-watchdog
```

Set `USBWD_MATCH` in the unit to your switch's hub first: the start of its uevent PRODUCT value, vendor and product in lowercase hex without leading zeros, each followed by a slash. `5e3/610/`, the default, is a Genesys Logic 05e3:0610 hub. `lsusb -t` shows the tree, and `grep PRODUCT /sys/bus/usb/devices/<hub>/uevent` shows the value (`<hub>` as in `3-3`).

Watch it with `journalctl -u usb-kvm-watchdog -f`: each attach logs one line, "healthy: ..." or what it found and did.

## Commands

```
usb-kvm-watchdog --daemon          wait for the hub to be attached, then watch it (run by systemd)
usb-kvm-watchdog 3-3               watch one hub once
usb-kvm-watchdog --reset-now 3-3   save diagnostics and reset its controller immediately
usb-kvm-watchdog --controller-check 0000:00:14.0
                                   reset that controller if it is dead (run by the daemon on removals)
--check in front of any of these   report only, never reset (needs no root)
```

## Settings

Environment variables, set in the unit:

- `USBWD_MATCH` (`5e3/610/`): the hub to watch, as above.
- `USBWD_STALL_SECS` (8): the device lock held this long is a stall.
- `USBWD_WATCH_SECS` (15): how long after an attach a stall may still begin.
- `USBWD_MAX_RESETS` (2) and `USBWD_RESET_WINDOW` (600): the automatic reset budget.
- `USBWD_SETTLE_SECS` (10): after a dead controller's reset, it is looked at again this much later.
- `USBWD_FORCE` (unset): 1 resets even with a mounted filesystem behind the controller.
- `USBWD_STATE` (`/run/usb-kvm-watchdog`) and `USBWD_LOG` (`/var/log/usb-kvm-watchdog`): its locks and its saved diagnostics.
- `USBWD_SYSFS` and `USBWD_KLOG`: a fake sysfs root and a fake kernel log, for the tests.

## Tests

```
./test-watchdog.sh ./usb-kvm-watchdog /path/to/a/new/folder
```

17 cases on a fake sysfs tree and a fake kernel log, through the script's own hooks: the hub watch's stall, failed enumeration and healthy paths, the dead controller (during a watch, on removals with no watch running, a death from before the latest bind, a bind line that has left the log, an unbound controller), the reset budget and one reset per death. The kernel lines are real ones from a controller death. It runs as a normal user and refuses root; nothing real is read or written, and the resets it lets happen write into the fake tree.

## Limits

- A controller that dies with no device on it sends no removal, so it is only caught at the service's next start.
- If the unbind works and the bind fails, the controller stays unbound and nothing retries.
- A stall that begins more than `USBWD_WATCH_SECS` after the attach is not watched.
- The removal check covers every xhci_hcd controller, not only the switch's.
- Written and run on Linux 6.14 with one Intel xHCI controller. The dead-controller path is tested on fake trees and on a replay of a real kernel log; it has not yet met a live controller death.

## Licence

MIT, see `LICENSE`.
