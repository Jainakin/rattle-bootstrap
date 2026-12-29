#!/bin/bash
# Runs one stage of upstream's bootstrap.sh, with the same calls in the same order.
# Usage (from the repo root): scripts/stage.sh STAGE
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out=$PWD/xfer
mkdir -p "$out"
cd upstream/rattle
source bootstrap/steps.sh
mkdir -p build/stage{1..5}
export ANTT_CACHE_DIR=$PWD/build/stage1/antt-cache

unpack() { tar -I zstd -xf "$out/$1.tar.zst"; rm -f "$out/$1.tar.zst"; }
pack() { local n=$1; shift; tar -I 'zstd -T0 -3' -cf "$out/$n.tar.zst" "$@"; ls -lh "$out/$n.tar.zst"; }
say() { echo "$1=$2" >> "${GITHUB_OUTPUT:-/dev/null}"; echo "$1=$2"; }

setsid "$here/heartbeat.sh" &
beat=$!
trap 'kill -- "-$beat" 2> /dev/null || kill "$beat" 2> /dev/null || true' EXIT

work=build/stage1/bootstrap.work

# Only finished results are kept. stage0.sh writes each one with an atomic mv and
# regenerates everything else, so an interrupted run leaves nothing half-written.
results() {
  (cd "$work" && find . -maxdepth 1 -type f -regextype posix-extended \
    -regex './((Syntax|Part|Mir)[0-9]+(_[A-Za-z0-9_]+)?|(Imported|Crate)_[A-Za-z0-9_]+|Ends|BuiltIn|Definers|Main)' | sort)
}
save_results() {
  results > "$work/RESULTS"
  [ -s "$work/RESULTS" ] || { echo "::error::stage 1 produced no results"; exit 1; }
  echo "saving $(wc -l < "$work/RESULTS") results"
  tar -C "$work" -I 'zstd -T0 -3' -cf "$out/$1.tar.zst" -T "$work/RESULTS"
  ls -lh "$out/$1.tar.zst"
}
load_results() { mkdir -p "$work"; tar -C "$work" -I zstd -xf "$out/$1.tar.zst"; rm -f "$out/$1.tar.zst"; }

case "$1" in
0)
  echo "Stage 0"
  build_antt
  generate_sources
  bootstrap/mounts/generate.sh
  # Upstream's notices.sh resolves each crate anew, which fails once a pinned version is yanked
  # (serde_core 1.0.229 is). This copy downloads the same pinned crate directly instead.
  python3 "$here/patch-notices.py" bootstrap/notices.sh bootstrap/notices-ci.sh
  bash bootstrap/notices-ci.sh
  rm bootstrap/notices-ci.sh
  pack base build/cargo/release/antt build/compiler build/notices
  ;;

frontend)
  # frontend PREV NEXT BUDGET_SECONDS LAST
  prev=$2 next=$3 budget=$4 last=$5
  unpack base
  [ "$prev" = none ] || load_results "$prev"
  before=0; [ ! -d "$work" ] || before=$(results | wc -l)
  export JOBS=${JOBS:-4} JOB_MEMORY=${JOB_MEMORY:-3}

  # The same script, stopped where the resumable part ends. It sits beside the original
  # because it finds its modules relative to its own folder.
  sed 's|^"$here/../../bootstrap/assemble.sh" made$|echo "front end done" >\&2; exit 0|' \
    reference/stage0/stage0.sh > reference/stage0/stage0-frontend.sh
  [ "$(grep -c 'front end done' reference/stage0/stage0-frontend.sh)" = 1 ]
  chmod +x reference/stage0/stage0-frontend.sh
  eval "$(declare -f compile_with_antt | sed 's|reference/stage0/stage0.sh|reference/stage0/stage0-frontend.sh|')"

  echo "Stage 1 (front end, resuming from $before results)"
  set +e
  # A new session, so that the whole tree can be stopped at the deadline.
  setsid bash -c 'set -euo pipefail; source bootstrap/steps.sh; '"$(declare -f compile_with_antt)"'; compile_with_antt build/stage1/bootstrap' &
  pid=$!
  waited=0 stopped=0
  while kill -0 "$pid" 2> /dev/null; do
    if [ "$waited" -ge "$budget" ]; then
      stopped=1
      kill -TERM -- "-$pid" 2> /dev/null; sleep 5; kill -KILL -- "-$pid" 2> /dev/null
      break
    fi
    sleep 5; waited=$((waited + 5))
  done
  wait "$pid"; code=$?
  set -e

  if [ "$code" = 0 ] && [ -e "$work/Main" ]; then
    save_results "$next"; say done true
  elif [ "$stopped" = 1 ]; then
    after=$(results | wc -l)
    [ "$after" -gt "$before" ] || { echo "::error::no progress in this slot"; exit 1; }
    save_results "$next"; say done false
    [ "$last" = 0 ] || { echo "::error::stage 1 front end did not finish in the last slot"; exit 1; }
  else
    echo "::error::stage 1 front end failed with exit code $code"; exit 1
  fi
  ;;

assemble)
  unpack base
  load_results "$2"
  export JOBS=${JOBS:-4} JOB_MEMORY=${JOB_MEMORY:-3}
  echo "Stage 1 (assembly)"
  compile_with_antt build/stage1/bootstrap
  require_plain_files build/stage1/bootstrap
  pack stage1 build/stage1/bootstrap
  ;;

2)
  unpack base; unpack stage1
  env -C ../antt cargo fetch --locked
  echo "Stage 2"
  compile_with_prover build/stage1/bootstrap build/stage2
  build_image
  link build/stage1/bootstrap build/stage2 rattle --image $image
  pack stage2 "$image" build/stage2/rattle
  ;;

3)
  unpack base; unpack stage2
  echo "Stage 3"
  optimize build/stage2/rattle build/stage3
  link build/stage2/rattle build/stage3 rattle --image $image
  pack stage3 "$image" build/stage3/rattle
  ;;

4)
  unpack base; unpack stage3
  echo "Stage 4"
  optimize build/stage3/rattle build/stage4 -O3 --profile compiler/cli/rattle/profile.txt
  link build/stage3/rattle build/stage4 rattle --image $image
  pack stage4 "$image" build/stage4
  ;;

5)
  unpack base; unpack stage4
  echo "Stage 5"
  optimize build/stage4/rattle build/stage5 -O3 --profile compiler/cli/rattle/profile.txt
  link build/stage4/rattle build/stage5 rattle --image $image

  diff --recursive --brief build/stage4 build/stage5
  install build/stage5/rattle build/rattle
  echo "Stages 4 and 5 are equal. The compiler is build/rattle, and no theorem covers it." | tee "$out/verified.txt"
  grep -q "Stages 4 and 5 are equal" "$out/verified.txt"
  sha256sum build/rattle
  mkdir -p "$out/release"
  cp build/rattle "$out/release/rattle"
  (cd "$out/release" && sha256sum rattle > rattle.sha256)
  tar -C build -czf "$out/release/rattle-notices.tar.gz" notices
  ;;

*) echo "unknown stage $1"; exit 2 ;;
esac
