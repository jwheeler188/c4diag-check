#!/bin/sh
# c4-survey.sh  rev 1.1  (Nov 29, 2026)
# Read-only hardware survey for the UART recovery tool project.
# Records: model and OS, rescue-shell/OS tools, partition layout, bootloader
# settings, watchdog details, console and USB. It changes nothing.
#
#   Usage:  sh c4-survey.sh            (normal survey)
#           sh c4-survey.sh peek       (also mounts unmounted partitions
#                                       READ-ONLY and lists their top level)
#
# MAC addresses, Control4 MAC-based names, serial numbers and IP addresses are
# masked, and network-share mounts (NAS, SMB/CIFS, NFS) are left out.
# It never opens /dev/watchdog (opening it can start a reboot timer).
# Works on BusyBox sh. Run as root. Share the output privately (DM), not in
# public channels.

# Some shells start scripts with an empty PATH; without this every tool
# looks missing (rev 1.0 bug).
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin${PATH:+:$PATH}; export PATH
PEEK=0; [ "$1" = "peek" ] && PEEK=1
MNT=/tmp/c4survey.$$

redact() {
  sed -e 's/[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]/<MAC>/g' \
      -e 's/\(serial[#_a-zA-Z]*[=:]\).*/\1<masked>/' \
      -e 's/\(ethaddr[0-9]*=\).*/\1<masked>/' \
      -e 's/\(ipaddr=\)[^ ]*/\1<masked>/g' -e 's/\(serverip=\)[^ ]*/\1<masked>/g' \
      -e 's/\(gatewayip=\)[^ ]*/\1<masked>/g' -e 's/\( ip=\)[^ ]*/\1<masked>/g' \
      -e 's/\(netmask=\)[^ ]*/\1<masked>/g' \
      -e 's/000[Ff][Ff][Ff][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]/<MAC>/g' \
      -e 's/\([^0-9.]\|^\)[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}\([^0-9.]\|$\)/\1<ip>\2/g' \
      -e 's/\(username=\)[^,]*/\1<masked>/g'
}
sec() { echo; echo "===== $1 ====="; }
have() { command -v "$1" >/dev/null 2>&1; }

{
echo "c4-survey rev 1.1   $(date -u 2>/dev/null)"

sec "1. Model and OS"
uname -a
for f in /proc/device-tree/model /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name /sys/class/dmi/id/board_name; do
  [ -r "$f" ] && echo "$f: $(tr -d '\0' < "$f")"
done
for f in /etc/os-release /etc/issue /etc/version /etc/c4i/version /control4/etc/version; do
  [ -r "$f" ] && { echo "--- $f"; head -8 "$f"; }
done
grep -m1 -i -E 'model name|^Hardware|^cpu model' /proc/cpuinfo
grep -m1 MemTotal /proc/meminfo

sec "2. Where are we (rescue shell or full OS)"
echo "PID 1: $(cat /proc/1/comm 2>/dev/null) ($(readlink /proc/1/exe 2>/dev/null))"
echo "root fs: $(awk '$2=="/"{print $1, $3, $4}' /proc/mounts)"
echo "uptime: $(cut -d' ' -f1 /proc/uptime) s"
echo "kernel cmdline:"; cat /proc/cmdline
echo "consoles:"; cat /proc/consoles 2>/dev/null

sec "3. Tools available"
for c in sh ash bash busybox mount umount blkid fdisk sfdisk parted lsblk losetup \
         cp mv rm ln chmod chown stat find tar gzip gunzip zcat dd cat head tail \
         sed awk grep sort md5sum sha256sum base64 uudecode od hexdump xxd \
         fw_printenv fw_setenv mkfs.ext4 e2fsck tune2fs debugfs fsck.vfat \
         sync reboot poweroff sleep date timeout watchdog wdctl \
         ip ifconfig udhcpc ping wget curl nc tftp dropbear ssh rz sz lrz; do
  if have "$c"; then printf '  %-12s yes  %s\n' "$c" "$(command -v "$c")"; else printf '  %-12s --\n' "$c"; fi
done
if have busybox; then echo "busybox applets:"; busybox --list 2>/dev/null | tr '\n' ' '; echo; fi

sec "4. Filesystems the kernel supports"
grep -v '^nodev' /proc/filesystems | tr -s '\t ' ' '

sec "5. Partition layout"
cat /proc/partitions
echo "--- partition names and sizes"
for b in /sys/class/block/*; do
  n=$(basename "$b")
  pn=$(grep '^PARTNAME=' "$b/uevent" 2>/dev/null | cut -d= -f2)
  sz=$(cat "$b/size" 2>/dev/null)
  ro=$(cat "$b/ro" 2>/dev/null)
  echo "  $n  sectors=$sz  ro=$ro  name=${pn:--}"
done
echo "--- blkid"
have blkid && blkid 2>/dev/null
echo "--- mounts (network shares left out)"
grep -v -E " (cifs|smb3|nfs|nfs4|fuse.sshfs) " /proc/mounts
for d in /dev/mmcblk0 /dev/mmcblk1 /dev/sda; do
  [ -b "$d" ] && have fdisk && { echo "--- fdisk -l $d"; fdisk -l "$d" 2>/dev/null; }
done

if [ $PEEK = 1 ]; then
  sec "5b. Read-only look inside unmounted partitions"
  mkdir -p $MNT
  for p in $(awk 'NR>2 && $4 ~ /p[0-9]+$|sd[a-z][0-9]+$/ {print $4}' /proc/partitions); do
    grep -q "^/dev/$p " /proc/mounts && { echo "  $p: already mounted"; continue; }
    if mount -o ro,noload "/dev/$p" $MNT 2>/dev/null || mount -o ro "/dev/$p" $MNT 2>/dev/null; then
      echo "--- /dev/$p ($(awk -v m=$MNT '$2==m{print $3}' /proc/mounts))"
      ls -la $MNT 2>/dev/null | head -40
      [ -e $MNT/recovery.scr ] && have sha256sum && echo "  recovery.scr sha256: $(sha256sum $MNT/recovery.scr | cut -c1-64)"
      [ -d $MNT/c4diag ] && echo "  !!! c4diag folder present on /dev/$p (kit backup). Please tell James."
      umount $MNT
    else
      echo "  $p: could not mount read-only (raw or unknown type)"
    fi
  done
  rmdir $MNT 2>/dev/null
fi

sec "6. Bootloader settings (read-only)"
if have fw_printenv; then
  echo "--- /etc/fw_env.config"; cat /etc/fw_env.config 2>/dev/null
  fw_printenv 2>&1
else
  echo "fw_printenv not available"
fi

sec "7. Watchdog (read-only; /dev/watchdog is NOT opened)"
ls -l /dev/watchdog* 2>/dev/null || echo "no /dev/watchdog device"
for w in /sys/class/watchdog/*; do
  [ -d "$w" ] || continue
  echo "--- $w"
  for a in identity state status timeout timeleft pretimeout nowayout bootstatus; do
    [ -r "$w/$a" ] && echo "  $a: $(cat "$w/$a" 2>/dev/null)"
  done
done
echo "--- kernel messages mentioning a watchdog"
dmesg 2>/dev/null | grep -i -E 'watchdog|wdt|wdog' | tail -15
echo "--- processes that may be petting it"
ps 2>/dev/null | grep -i -E 'watchdog|wdt' | grep -v grep

sec "8. USB storage"
ls /dev/sd* 2>/dev/null || echo "no /dev/sd* devices (plug a USB stick in before running to test)"
for u in /sys/bus/usb/devices/*; do
  [ -r "$u/product" ] && echo "  $(basename "$u"): $(cat "$u/product")"
done
echo
echo "===== end of survey ====="
} 2>&1 | redact
