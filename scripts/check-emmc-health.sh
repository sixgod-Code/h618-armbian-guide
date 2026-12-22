#!/usr/bin/env bash
# Quick eMMC Health, Temperature & Gigabit Link Inspector for ARM TV Boxes (H618 / S905x / RK3566)

set -euo pipefail

echo "=== SYSTEM ==="
echo "Hostname : $(hostname)"
echo "Kernel   : $(uname -r)"
echo "Memory   : $(free -h | awk '/^Mem:/ {print $3 " / " $2 " (avail: " $7 ")"}')"

echo "=== NETWORK ==="
ip -4 -br addr | grep -v '^lo ' || true
ethtool eth0 2>/dev/null | grep -E "Speed|Duplex|Link detected" || true

echo "=== THERMAL ==="
for z in /sys/class/thermal/thermal_zone*; do
  [[ -r "$z/temp" ]] || continue
  t=$(cat "$z/temp")
  type=$(cat "$z/type" 2>/dev/null || basename "$z")
  printf "  %-14s : %.1f°C\n" "$type" "$(awk "BEGIN{print $t/1000}")"
done

echo "=== EMMC HEALTH ==="
decode_wear() {
  case "$1" in
    0x00) echo "Not defined" ;;
    0x01) echo "0% - 10% used (Excellent)" ;;
    0x02) echo "10% - 20% used (Great)" ;;
    0x03) echo "20% - 30% used (Good)" ;;
    0x04) echo "30% - 40% used (Good)" ;;
    0x05) echo "40% - 50% used (Normal)" ;;
    0x06) echo "50% - 60% used (Moderate)" ;;
    0x07) echo "60% - 70% used (Aged)" ;;
    0x08) echo "70% - 80% used (Warning)" ;;
    0x09) echo "80% - 90% used (High Wear)" ;;
    0x0a) echo "90% - 100% used (Critical)" ;;
    0x0b) echo ">100% Exceeded Rated Life" ;;
    *) echo "Unknown ($1)" ;;
  esac
}

decode_eol() {
  case "$1" in
    0x01) echo "Normal (Spare blocks healthy)" ;;
    0x02) echo "Warning (80% reserved blocks consumed)" ;;
    0x03) echo "Urgent (90%+ reserved blocks consumed)" ;;
    *) echo "Unknown ($1)" ;;
  esac
}

for b in /sys/block/mmcblk*; do
  [[ -d "$b/device" ]] || continue
  dev=$(basename "$b")
  dtype=$(cat "$b/device/type" 2>/dev/null || true)
  [[ "$dtype" == "MMC" ]] || continue
  echo "--- /dev/$dev ---"
  for f in name manfid oemid date serial; do
    [[ -r "$b/device/$f" ]] && printf "  %-13s : %s\n" "$f" "$(cat "$b/device/$f")"
  done
  if [[ -r "$b/device/life_time" ]]; then
    read -r la lb < "$b/device/life_time"
    echo "  life_time     : $la (Type A: $(decode_wear "$la")) | $lb (Type B: $(decode_wear "$lb"))"
  fi
  if [[ -r "$b/device/pre_eol_info" ]]; then
    eol=$(cat "$b/device/pre_eol_info")
    echo "  pre_eol_info  : $eol ($(decode_eol "$eol"))"
  fi
done
