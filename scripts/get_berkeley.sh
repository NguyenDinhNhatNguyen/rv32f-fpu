#!/usr/bin/env bash
# Fetches and builds Berkeley SoftFloat and TestFloat (reference model and vector generator)
# with the RISC-V NaN and conversion rules. Pinned commits, nothing is copied into this repo.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/berkeley && cd build/berkeley
fetch() {
  if [ ! -d "$1/.git" ]; then
    git init -q "$1"
    git -C "$1" remote add origin "https://github.com/ucb-bar/$1"
  fi
  git -C "$1" fetch -q --depth 1 origin "$2"
  git -C "$1" -c advice.detachedHead=false checkout -q "$2"
}
fetch berkeley-softfloat-3 c7108fe3ed4138751b141840b1cc359af0f1d445
fetch berkeley-testfloat-3 5dc488743ce3a2a39eb405a061e6b3696a945ac8
P=Linux-x86_64-GCC
make -s -j"$(nproc)" -C berkeley-softfloat-3/build/$P SPECIALIZE_TYPE=RISCV
make -s -j"$(nproc)" -C berkeley-testfloat-3/build/$P testfloat_gen
