#!/usr/bin/env bash
# Runs a target of ./Makefile inside the pinned ORFS container.
# pd/ is mounted at /work and the repository root (for rtl/) read-only at /repo.
# Usage: ./run.sh [target] [VAR=value ...]     e.g. ./run.sh all CLK_PERIOD=15
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=$(cat orfs.image)
# MSYS_NO_PATHCONV keeps Git Bash on Windows from rewriting /work.
HERE=$(pwd -W 2>/dev/null || pwd)
REPO=$(cd .. && (pwd -W 2>/dev/null || pwd))
MSYS_NO_PATHCONV=1 docker run --rm -v "$HERE:/work" -v "$REPO:/repo:ro" -w /work "$IMAGE" \
  bash -c 'source /OpenROAD-flow-scripts/env.sh >/dev/null && make -f /work/Makefile "$@"' _ "${@:-all}"
