"""Testability rules on the elaborated RTL (Yosys JSON after proc + flatten).

Usage: dft_rules.py <lint.json> <yosys check log>
Rules follow the pre-scan checklist: scannable flops, clock and async reset driven from top pins,
no clock gating, no latches, no combinational loops, no tri-states, no memories.
"""
import collections
import json
import re
import sys

TOP = "rv32f_fpu"
CLK_PORT, RST_PORT = "clk_i", "rst_ni"
FLOPS = {"$dff", "$dffe", "$adff", "$adffe", "$sdff", "$sdffe", "$sdffce", "$dffsr", "$dffsre", "$aldff", "$aldffe"}
# Flop kinds with a matching sky130_fd_sc_hd scan cell (sdfxtp, sdfrtp/sdfstp, sdfbbn).
SCANNABLE = FLOPS - {"$aldff", "$aldffe"}
LATCHES = {"$dlatch", "$adlatch", "$dlatchsr", "$sr"}

mod = json.load(open(sys.argv[1]))["modules"][TOP]
check_log = open(sys.argv[2]).read()
port = {n: p["bits"] for n, p in mod["ports"].items()}
cells = mod["cells"]
names = {}
for n, net in mod["netnames"].items():
    if not n.startswith("$"):
        for b in net["bits"]:
            names.setdefault(b, n)

types = collections.Counter(c["type"] for c in cells.values())
flops = {n: c for n, c in cells.items() if c["type"] in FLOPS}
def param(c, k, default=1):
    p = c["parameters"].get(k, default)
    return int(p, 2) if isinstance(p, str) else p  # Yosys JSON writes parameters as binary strings


nbits = sum(param(c, "WIDTH") for c in flops.values())


def sig(bits):
    return names.get(bits[0], str(bits)) if bits else "-"


def src(c):
    return c.get("attributes", {}).get("src", "?")


rows = []  # (rule, status, detail lines)
v = [f"{src(c)}: {n} ({c['type']})" for n, c in flops.items() if c["type"] not in SCANNABLE]
rows.append(("Every flop scannable", v))
v = [f"{src(c)}: {n} clock={sig(c['connections']['CLK'])}" for n, c in flops.items()
     if c["connections"]["CLK"] != port[CLK_PORT]]
rows.append((f"Clock from top pin {CLK_PORT} (no gating, no derived clock)", v))
v = [f"{src(c)}: {n}" for n, c in flops.items() if param(c, "CLK_POLARITY") == 0]
rows.append(("Single clock edge (posedge)", v))
v = []
for n, c in flops.items():
    for pin in ("ARST", "SET", "CLR", "AD", "ALOAD"):
        b = c["connections"].get(pin)
        if b is None:
            continue
        if pin == "ARST" and b == port[RST_PORT]:
            continue
        if pin in ("SET", "CLR") and all(x == port[RST_PORT][0] for x in b):
            continue
        v.append(f"{src(c)}: {n} {pin}={sig(b)}")
rows.append((f"Async set/reset only from top pin {RST_PORT}", v))
rows.append(("No latches", [f"{src(c)}: {n} ({c['type']})" for n, c in cells.items() if c["type"] in LATCHES]))
m = re.search(r"Found and reported (\d+) problems", check_log)
loops = [l.strip() for l in check_log.splitlines() if "loop" in l.lower()]
rows.append(("No combinational loops / multiple drivers (yosys check)",
             loops if loops else ([] if m and m.group(1) == "0" else [f"check: {m.group(0) if m else 'no summary'}"])))
rows.append(("No tri-states", [f"{src(c)}: {n}" for n, c in cells.items() if c["type"] == "$tribuf"]))
rows.append(("No memories to wrap (MBIST)", [f"{src(c)}: {n} ({c['type']})" for n, c in cells.items() if c["type"].startswith("$mem")]))

print(f"DFT testability lint - top {TOP}")
print(f"flop cells: {len(flops)} ({nbits} bits); types: " + ", ".join(f"{t} {k}" for t, k in sorted(types.items()) if t in FLOPS))
print(f"yosys check: {m.group(0) if m else 'no summary line'}")
print()
fails = 0
for rule, viol in rows:
    st = "PASS" if not viol else f"FAIL ({len(viol)})"
    fails += bool(viol)
    print(f"{st:10s} {rule}")
    for x in viol[:20]:
        print(f"           - {x}")
    if len(viol) > 20:
        print(f"           ... {len(viol) - 20} more")
print()
print(f"rules failed: {fails} of {len(rows)}")
