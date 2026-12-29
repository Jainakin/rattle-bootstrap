#!/bin/bash
# Prepares a runner: checks AVX2, frees disk, adds swap, fetches the pinned upstream source.
set -euo pipefail

if ! grep -qw avx2 /proc/cpuinfo; then
  echo "::error::This runner's CPU has no AVX2, which Rattle requires. Re-run the job to get another runner."
  exit 1
fi
echo "avx2: present"
lscpu | grep -E 'Model name|^CPU\(s\)' || true
[ "$(uname -m)" = x86_64 ] || { echo "::error::x86-64 is required"; exit 1; }

sudo rm -rf /usr/share/dotnet /opt/ghc /usr/local/.ghcup /usr/local/lib/android /usr/local/share/boost /usr/share/swift &
cleanup=$!
command -v zstd > /dev/null || { sudo apt-get update -qq && sudo apt-get install -y -qq zstd; }

git init -q upstream
git -C upstream fetch -q --depth 1 https://github.com/anthropics/rattle "$UPSTREAM_SHA"
git -C upstream checkout -q --detach FETCH_HEAD
[ "$(git -C upstream rev-parse HEAD)" = "$UPSTREAM_SHA" ]
wait "$cleanup"

# Upstream asks for 32 GiB. Swap gives the 16 GiB runner headroom for short peaks.
free_gib=$(df -BG --output=avail /mnt | tail -1 | tr -dc 0-9)
swap_gib=$(( free_gib > 40 ? 16 : (free_gib > 24 ? 8 : 0) ))
if [ "$swap_gib" -gt 0 ]; then
  sudo fallocate -l "${swap_gib}G" /mnt/rattle.swap
  sudo chmod 600 /mnt/rattle.swap
  sudo mkswap /mnt/rattle.swap > /dev/null
  sudo swapon /mnt/rattle.swap
fi
free -h
df -h / /mnt

if [ "${NEED_RUST:-0}" = 1 ]; then
  (cd upstream/antt && { rustup show active-toolchain > /dev/null 2>&1 || rustup toolchain install; } && rustup target add x86_64-unknown-linux-musl && rustc --version)
fi
