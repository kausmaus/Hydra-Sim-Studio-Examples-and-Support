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

# The library's setup checks only print a message, and they look only just before the clock edge:
# data that arrives after the edge is late too, but passes them. So for each setup check add a
# check after the edge. What this edge launches arrives no sooner than a flip-flop's
# clock-to-output delay, so an input that changes earlier than that is still from the cycle before.
# Each check has a notifier, and the violations are counted where the UVM bench reads them
# (tb_top.tim), so that a test with violations fails.
def count_violations(text):
    most = 0                     # timing checks in one specify block

    def specify(m):
        nonlocal most
        block, n = m[0], 0
        launch = re.findall(r"\(posedge \w+ => [^=]*\) = (\d+);", block)
        if not launch:
            return block
        late = min(map(int, launch))

        def check(c):
            nonlocal n
            n += 2
            return (f"{c[1]}$setup({c[2]}, {c[3]}, {c[4]}, bad{n - 1});\n"
                    f"{c[1]}$hold({c[3]}, {c[2]}, {late}, bad{n});  // late data")
        block = re.sub(r"^([ \t]*)\$setup\((\w+(?:\[[^\]]*\])?), (posedge [^,]+), (.*)\);", check, block, flags=re.M)
        most = max(most, n)
        return block
    text = re.sub(r"^\tspecify\n.*?^\tendspecify\n", specify, text, flags=re.M | re.S)
    if most:                     # one notifier a check: a shared one, toggled twice at once, would not change
        bad = [f"bad{i + 1}" for i in range(most)]
        text = text.replace("`ifdef TIMING\n", "`ifdef TIMING\n\treg %s;\n\talways @(%s)\n"
                            "\t\ttb_top.tim.timing_violations = tb_top.tim.timing_violations + 1;\n"
                            % (", ".join(b + " = 0" for b in bad), " or ".join(bad)), 1)
    return text


print("// Extracted by used_cells.py from Yosys's ice40/cells_sim.v: the %d models this netlist\n"
      "// uses, of its %d. The only change: each setup check has a\n// notifier that counts violations in tb_top.tim.timing_violations, and a check for late data. Yosys is under the ISC licence.\n"
      "//\n"
      "// The delays (specify blocks) are compiled when TIMING and one device family are defined:\n"
      "// ICE40_HX, ICE40_LP or ICE40_U. They are in ps, measured by Project IceStorm.\n"
      % (len(used), len(models)))
print(library[: library.index("// SiliconBlue IO Cells")].rstrip())  # `timescale and macros
for name, count in used.most_common():
    print("\n// %s: %d instances" % (name, count))
    print(count_violations(models[name]), end="")
