#!/usr/bin/env bash
# Quick area check of the whole chip on IHP SG13CMOS5L cells, close to the
# layout flow's synthesis (LibreLane SYNTH_STRATEGY "AREA 0": no ABC buffering,
# I/O pad cells never used). Minutes instead of a 2-hour layout run, so each
# area change can be measured before it goes to GitHub.
#
# Usage: syn/chip/synth_chip.sh [flat|hier] [extra yosys defines, e.g. -DFOO]
#   flat  one flattened netlist (what the layout flow builds); prints total area
#   hier  keeps the module hierarchy and prints the area of every module
# Needs: scripts/fetch_deps.sh (IHP liberty files).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MODE=${1:-flat}; shift || true
DEFS="-DPROTOEMU_ASIC -DSYNTHESIS $*"
LIB=$ROOT/deps/IHP-Open-PDK/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
YOSYS=${YOSYS:-yowasp-yosys}
OUT=$ROOT/syn/chip/out; mkdir -p "$OUT"
TOP=tt_um_singhgaurav1_protoemu
SRC=$(python3 - "$ROOT" <<'EOF'
import re, sys
root = sys.argv[1]
files, on = [], False
for line in open(f"{root}/info.yaml"):
    if line.strip().startswith("source_files:"):
        on = True; continue
    if on:
        m = re.match(r'\s*-\s*"?([^"\s]+)"?', line)
        if not m: break
        files.append(f"{root}/src/{m.group(1)}")
print(" ".join(files))
EOF
)
# Relative paths: the WASM Yosys can only open files inside the repo tree.
SRC_REL=$(for f in $SRC; do realpath --relative-to="$ROOT" "$f"; done | tr '\n' ' ')
LIB_REL=$(realpath --relative-to="$ROOT" "$LIB")
OUT_REL=$(realpath --relative-to="$ROOT" "$OUT")
FLAT=""; [ "$MODE" = flat ] && FLAT="-flatten"
cat > "$OUT/chip_$MODE.ys" <<EOF
read_liberty -lib $LIB_REL
read_verilog $DEFS $SRC_REL
hierarchy -top $TOP
synth -top $TOP $FLAT
dfflibmap -liberty $LIB_REL -dont_use *IOPad*
abc -liberty $LIB_REL -dont_use *IOPad*
hilomap -hicell sg13cmos5l_tiehi L_HI -locell sg13cmos5l_tielo L_LO
opt_clean -purge
tee -o $OUT_REL/chip_$MODE.stat stat -liberty $LIB_REL
EOF
cd "$ROOT"
$YOSYS -q -l "$OUT_REL/chip_$MODE.log" "$OUT_REL/chip_$MODE.ys" >/dev/null
if [ "$MODE" = flat ]; then
  grep "Chip area for module '\\\\$TOP'" "$OUT/chip_$MODE.stat" | tail -1
else
  awk '/^=== /{m=$2} /Chip area for module/{print m, $NF}' "$OUT/chip_$MODE.stat"
fi
