#!/usr/bin/env python3
"""Copy the models of the iCE40 cells a Yosys netlist uses out of Yosys's ice40/cells_sim.v.

usage: used_cells.py NETLIST.v CELLS_SIM.v > cells/ice40_cells.v
"""
import collections
import re
import sys

netlist, library = (open(p, encoding="utf-8").read() for p in sys.argv[1:3])
used = collections.Counter(re.findall(r"^\s*(SB_\w+) (?:#\(|\\|\w)", netlist, re.M))

# each model: its (* attributes *), then module ... endmodule
models = {m[1]: m[0] for m in
          re.finditer(r"(?:^\(\*[^\n]*\*\)\n)*^module (SB_\w+) .*?^endmodule\n", library, re.M | re.S)}

missing = sorted(set(used) - set(models))
if missing:
    sys.exit("no model in %s for: %s" % (sys.argv[2], " ".join(missing)))

print("// Extracted by used_cells.py from Yosys's ice40/cells_sim.v: the %d models this netlist\n"
      "// uses, of its %d. The code is unchanged. Yosys is under the ISC licence.\n"
      "//\n"
      "// The delays (specify blocks) are compiled when TIMING and one device family are defined:\n"
      "// ICE40_HX, ICE40_LP or ICE40_U. They are in ps, measured by Project IceStorm.\n"
      % (len(used), len(models)))
print(library[: library.index("// SiliconBlue IO Cells")].rstrip())  # `timescale and macros
for name, count in used.most_common():
    print("\n// %s: %d instances" % (name, count))
    print(models[name], end="")
