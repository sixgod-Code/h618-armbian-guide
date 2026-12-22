#!/usr/bin/env bash
# Allwinner H618 (TDC-KM-128G / PaiNet-P3) Armbian eMMC Protection & Hardening Script
# Safe to run on either TF golden-master card or installed eMMC system.

set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run as root."
  exit 1
fi

echo "[1/6] Configuring armbian-ramlog (128M) & armbian-zram-config..."
if [[ -f /etc/default/armbian-ramlog ]]; then
  [[ -f /etc/default/armbian-ramlog.bak ]] || cp -a /etc/default/armbian-ramlog /etc/default/armbian-ramlog.bak
  sed -i 's/^ENABLED=.*/ENABLED=true/; s/^SIZE=.*/SIZE=128M/' /etc/default/armbian-ramlog
fi
systemctl enable armbian-zram-config armbian-ramlog

echo "[2/6] Setting systemd-journald to volatile memory (24M max)..."
mkdir -p /etc/systemd/journald.conf.d
cat <<'EOF' > /etc/systemd/journald.conf.d/99-volatile.conf
[Journal]
Storage=volatile
RuntimeMaxUse=24M
EOF
rm -rf /var/log/journal/* 2>/dev/null || true

echo "[3/6] Tuning kernel dirty page writeback for eMMC longevity..."
cat <<'EOF' > /etc/sysctl.d/99-emmc-tune.conf
vm.dirty_background_ratio=8
vm.dirty_ratio=20
vm.swappiness=60
EOF
sysctl -p /etc/sysctl.d/99-emmc-tune.conf

echo "[4/6] Disabling LLMNR (UDP/TCP 5355)..."
mkdir -p /etc/systemd/resolved.conf.d
cat <<'EOF' > /etc/systemd/resolved.conf.d/99-no-llmnr.conf
[Resolve]
LLMNR=no
EOF

echo "[5/6] Disabling unused services and background apt timers..."
UNUSED_UNITS=(
  wpa_supplicant.service
  rpcbind.service
  rpcbind.socket
  nfs-blkmap.service
  openvpn.service
  unattended-upgrades.service
  apt-daily.timer
  apt-daily-upgrade.timer
  rsyslog.service
)
for u in "${UNUSED_UNITS[@]}"; do
  if systemctl list-unit-files "$u" 2>/dev/null | grep -q "$u"; then
    systemctl disable --now "$u" 2>/dev/null || systemctl disable "$u" 2>/dev/null || true
    echo "  disabled: $u"
  fi
done

echo "[6/6] Archiving 3 redundant Armbian cron jobs & setting Asia/Shanghai timezone..."
mkdir -p /root/cron_disabled_bak
for cf in /etc/cron.d/armbian-check-battery /etc/cron.d/armbian-updates /etc/cron.daily/armbian-featured; do
  if [[ -f "$cf" ]]; then
    mv "$cf" /root/cron_disabled_bak/
    echo "  archived cron: $cf"
  fi
done
timedatectl set-timezone Asia/Shanghai 2>/dev/null || true

echo "Done! Reboot recommended to activate ZRAM / Ramlog / volatile journald cleanly."
