#!/bin/bash
# Heartbeat, since a healthy stage can be silent for an hour.
while sleep 600; do
  mem=$(free -m | awk '/Mem/ {printf "mem used %s/%s MiB", $3, $2} /Swap/ {printf ", swap used %s MiB", $3}')
  echo "[heartbeat $(date -u +%H:%M) UTC] $mem, $(find build -type f | wc -l) files in build/"
done
