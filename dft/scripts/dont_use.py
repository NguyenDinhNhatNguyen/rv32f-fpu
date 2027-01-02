"""Copy a Liberty file, adding dont_use to cells that synthesis must not pick.

Scan flops (sdf*) are left for scan insertion; enable flops (edf*) are avoided so every flop maps
to dfxtp/dfrtp/dfstp, whose scan versions (sdfxtp/sdfrtp/sdfstp) OpenROAD scan_replace can swap in; probe/lpflow follow the ORFS sky130hd DONT_USE list.
Usage: dont_use.py <in.lib> <out.lib>
"""
import re
import sys

PAT = re.compile(r'^(\s*cell\s*\(\s*"?(sky130_fd_sc_hd__(?:sdf|sedf|edf|probe|lpflow)\w*)"?\s*\)\s*\{)')
src, dst = sys.argv[1], sys.argv[2]
n = 0
with open(src) as f, open(dst, "w") as g:
    for line in f:
        g.write(line)
        if PAT.match(line):
            g.write("    dont_use : true;\n")
            n += 1
print(f"dont_use added to {n} cells")
assert n > 0, "no cell matched, liberty format changed?"
