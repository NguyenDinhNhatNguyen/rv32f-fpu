#!/usr/bin/env bash
# DFT flow for rv32f_fpu on sky130hd.
# dft/ is mounted at /work and the repository root (for rtl/) read-only at /repo.
#   ./run.sh all        src lint synth scan sta (ORFS container) + sim (host Icarus) + atpg (Fault container)
#   ./run.sh <target>   one Makefile target inside the ORFS container (src lint synth scan sta lec)
#   ./run.sh sim        scan-chain test with Icarus on the host
#   ./run.sh atpg       stuck-at ATPG with Fault
set -euo pipefail
cd "$(dirname "$0")"
HERE=$(pwd -W 2>/dev/null || pwd)
REPO=$(cd .. && (pwd -W 2>/dev/null || pwd))
ORFS_IMAGE=$(cat orfs.image)
FAULT_IMAGE=ghcr.io/aucohl/fault:latest

orfs() {
  # MSYS_NO_PATHCONV keeps Git Bash on Windows from rewriting /work.
  MSYS_NO_PATHCONV=1 docker run --rm -v "$HERE:/work" -v "$REPO:/repo:ro" -w /work "$ORFS_IMAGE" \
    bash -c 'source /OpenROAD-flow-scripts/env.sh >/dev/null && make -f /work/Makefile "$@"' _ "$@"
}

case "${1:-all}" in
  sim)  bash scripts/sim_scan.sh ;;
  atpg) MSYS_NO_PATHCONV=1 docker run --rm -e FAULT_ATPG="${FAULT_ATPG:-0}" -v "$HERE:/work" -w /work "$FAULT_IMAGE" bash scripts/atpg.sh ;;
  all)  orfs src lint synth scan sta lec && bash scripts/sim_scan.sh && "$0" atpg ;;
  *)    orfs "$@" ;;
esac
