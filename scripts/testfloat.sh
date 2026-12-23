#!/usr/bin/env bash
# Runs TestFloat vectors for every operation it covers, in all five rounding modes.
# Usage: scripts/testfloat.sh [level]   (1 = default, 2 = about 100 times more vectors)
set -euo pipefail
cd "$(dirname "$0")/.."
export LEVEL=${1:-1} TB=${TB:-build/tb_fpu}
export GEN=build/berkeley/berkeley-testfloat-3/build/Linux-x86_64-GCC/testfloat_gen
run_one() {
  set -o pipefail
  # Level 2 has billions of three-operand vectors, so mulAdd stays at level 1.
  local level=$LEVEL
  [ "$1" = madd ] && level=1
  "$GEN" -level "$level" -tininessafter -exact "$4" "$2" | "$TB" vec "$1" "$3"
}
export -f run_one
out=build/testfloat_l$LEVEL.txt
status=0
for op in add:f32_add sub:f32_sub mul:f32_mul div:f32_div sqrt:f32_sqrt madd:f32_mulAdd eq:f32_eq lt:f32_lt le:f32_le \
          f2i:f32_to_i32 f2u:f32_to_ui32 i2f:i32_to_f32 u2f:ui32_to_f32; do
  for rm in rne:-rnear_even rtz:-rminMag rdn:-rmin rup:-rmax rmm:-rnear_maxMag; do
    echo "${op%%:*} ${op##*:} ${rm%%:*} ${rm##*:}"
  done
done | xargs -P "$(nproc)" -L 1 bash -c 'run_one "$@"' _ > "$out" || status=1
sort "$out"
awk '$1=="PASS"{p++; n+=$3} END{printf "%d of 65 runs passed, %d vectors\n", p, n; exit p!=65}' "$out" || status=1
exit $status
