# UART recovery tool: hardware survey

We're building a tool that restores a controller the c4diagd kit has armed, over the debug serial port (UART), without the attacker's key. The kit keeps a backup of everything it changed on the controller's recovery partition, so an undo is possible offline. To build the tool for every model, we need a few facts about each one. Everything here is **read-only**, except the watchdog test in Part C, which only lets a spare unit reboot itself.

**Please send results by DM to James - W5PL (Discord), not in public channels.** The output masks MAC addresses, serial numbers and IP addresses, but give it a quick look before you send it.

## What we're collecting per model

| Model | UART pinout | Break into rescue shell | Rescue-shell tools | Partition layout | Watchdog |
|---|---|---|---|---|---|
| CA-1 | have | `c4` | needed | partly (recovery = mmcblk1p3); clean config from an older OS | needed |
| EA-3 | have | `c4` (works after a watchdog reset too) | have: BusyBox 1.27.1 with dd, md5sum, sha1sum (no sha256sum), tar, gzip, xz, find, diff, e2fsck; ext4 + vfat; USB stick = /dev/sda1 | have: p1 rootfs 6 GiB, p2 recovery 1 GiB, p3 logs 32 MiB, boot0/1, 16 MiB SPI flash (mtdblock0) | 300 s from the bootloader's "WDT Enable" line (~290 s usable in the shell); no /dev/watchdog |
| CORE 1 / 3 / 5 / Lite | **needed** | `c4` (to confirm) | needed | partly (recovery = mmcblk0p2) | needed |
| CA-10 | **needed** (console is ttyS5, 115200; header location and voltage unknown, may be RS-232 rather than 3.3 V, check before connecting) | `c4` (to confirm) | needed from the rescue shell (full-OS survey in hand) | have: two SSDs mirrored with Linux software RAID (md): boot, swap, recfs, rootfs, persistent, boot_recovery on each; EFI boot, no U-Boot/fw_printenv | IT8686 hardware watchdog, 60 s, cannot be stopped once started; reset every 10 s by /sbin/watchdog in the full OS. Behaviour in the rescue shell needed |
| EA-1 / EA-5 | **needed** | `c4` (to confirm) | needed | needed | needed |
| HC-250 / HC-800 | **needed** | `c4` (to confirm) | needed | needed | needed |

**Pin order tip (from FiniteLabs):** every board seen so far (EA, CORE and CA) has a small dot marking the start of the debug header, and the pin order from that dot is the same on all of them. On the EA-3 the dot is next to TX, so from the dot: **TX, GND, RX, +3.3 V**. If your board matches, a photo showing the dot is enough.

For pinouts: a photo of the debug header with the pins labelled (GND, TX, RX, VCC) is ideal. All Control4 debug UARTs are 3.3 V, so use a 3.3 V USB-serial adapter and leave VCC unconnected.

## Part A: survey a running controller (over SSH)

Covers OS version, tools, partition layout, bootloader settings and watchdog. Takes a few seconds and changes nothing.

```sh
sh c4-survey.sh > survey.txt
```

To also look inside partitions that aren't mounted (mounted **read-only**, top level only), which tells us where the recovery files live:

```sh
sh c4-survey.sh peek > survey.txt
```

If the peek finds a `c4diag` folder on any partition, that's the kit's backup: please tell James before doing anything else with that unit.

## Part B: commands for the rescue shell (over UART)

Break into the rescue shell (type `c4` + Enter at the prompt during boot), set your terminal to log everything, then type or paste these one line at a time. If a command says "not found", that's the answer: carry on with the next one.

```sh
mount -t proc proc /proc 2>/dev/null; mount -t sysfs sys /sys 2>/dev/null
cat /proc/1/comm; uname -a; cat /proc/cmdline
cat /proc/uptime
busybox --list | tr '\n' ' '
for c in mount umount blkid fdisk cp mv chmod tar gzip dd sed awk sha256sum base64 fw_printenv fw_setenv e2fsck sync reboot; do printf '%s: ' $c; command -v $c || echo MISSING; done
grep -v nodev /proc/filesystems
cat /proc/partitions
for b in /sys/class/block/*; do echo "$(basename $b) $(grep PARTNAME $b/uevent)"; done
ls -l /dev/watchdog* /sys/class/watchdog/ 2>&1
cat /sys/class/watchdog/watchdog0/timeout /sys/class/watchdog/watchdog0/timeleft 2>&1
ls /dev/sd* 2>&1
cat /proc/uptime
```

Then plug a USB stick in, wait 10 seconds, and run `ls /dev/sd*` again. Note whether it appears.

## Part C: watchdog timing (spare or test unit only)

Some models reset themselves a few minutes after you stop the boot. The tool has to work within that window, or keep resetting the timer.

1. Break into the rescue shell and note the time (your terminal log's timestamp is fine).
2. Type `cat /proc/uptime` and leave the unit alone.
3. If it reboots by itself, note the time again and send both times. If it's still in the shell after 15 minutes, send that instead.
4. If `/sys/class/watchdog/watchdog0/timeleft` exists, this shows the countdown every 30 seconds (it only reads, it doesn't reset anything):

   ```sh
   while true; do cat /proc/uptime /sys/class/watchdog/watchdog0/timeleft; sleep 30; done
   ```

Please don't write to `/dev/watchdog` on a customer's unit. We'll test that on our own test units.

## Clean reference files (by DM only)

If you have a **clean, never-exposed** unit, two more things help a lot. They're Control4's files, so please send them privately and don't post them:

- the output of `fw_printenv` (the script masks serials and MACs)
- the sha256 of `recovery.scr` on the recovery partition (`peek` prints it), and, if James asks, the file itself

Please also note the Control4 OS version, since these files change between versions.

Thank you. Every model we get covered is one more model the tool can recover.
