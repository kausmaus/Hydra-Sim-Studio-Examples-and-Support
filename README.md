# Hydra Sim Studio — Verilog Simulator (free 2-State & premium 4 state)

Run, visualize, and replay 2-state Verilog simulations with an integrated AI assistant—step-by-step, directly inside your favorite IDE.  

Compatible with VS Code, Cursor, Anti-gravity ,VSCodium, Windsurf, and any editor supporting the Open VSX Registry.

**Note:** _with release 1.4.0 Hydra now supports verilog 2005, However the free version will continue to be 2 state with 4-state simulator will be premium addon, upcoming projects are SystemVerilorg, and Gate-Level simulation support._



## Addons
- [**System Verilog**](https://hydrasim.ai/addons/system_verilog) : the System verilog Addon allows you to simulate system verilog files and observe the relevant waveform and analyse the data. you get access to advance waveform with structural view and the CLI for free with this add-on

- [**Verilog 4-State Simulator**](https://hydrasim.ai/addons/four_state) : Get the complete access to verilog 2005 semantics for your simulation needs
- [**Hydra CLI**] : CLI interface for GDB Style simulation Debug, Plug any AI to Hydra via MCP. Built into the extension, and unlocked with any add-on.


&#8195;&#8195;&#8195;**Checkout [Hydra Store](https://hydrasim.ai) for more info**

---

## Features

- **Run Simulation** — Execute the open Verilog file through the Hydra simulator with a single shortcut.
- **Step-by-Step Replay** — Navigate forward and backward through simulation timeline frames, one event queue step at a time.
- **Color-Coded Queue Highlights** — Lines are highlighted by event queue membership (Active, Inactive, NBA, Monitor, Future, and Reactive for SystemVerilog runs) at every step.
- **Inline Signal Annotations** — Signal values and simulation time are annotated inline, next to their declaration lines.
- **Live Waveform Viewer** — A canvas-based waveform panel opens in a new window, updating automatically as you step. Type a time into its time field to jump straight there.
- **Simulation Windows** — A run that stops at `max_sim_cycles` continues one window at a time: stepping or jumping past its end simulates the next window.
- **Record Range** — Record only the stretch you care about: `record_start` and `record_end` keep long runs small on disk. See [Recording part of a run](#recording-part-of-a-run-record_start-and-record_end).
- **Frozen Waveform Comparison** — Re-running the simulation freezes the previous waveform panel in place so you can compare runs side by side.
- **Legend Overlay** — A floating color legend stays pinned to the bottom of the viewport while simulation is active.
- **AI RTL Assistant** — A chat panel that explains your design, generates Verilog, debugs your simulation and guides you through Hydra Sim Studio. It opens automatically whenever a Verilog file is already open.
- **Compile Workspace** — Compile all `.v`/`.sv` files listed under `sources:` in hydra.yaml through the Hydra simulator for module-lookup and syntax checking.
- **Inline Error Diagnostics** — Saving a `.v`/`.sv` source file recompiles in the background and reports errors and warnings as squiggles in the editor and in the Problems panel (not while a replay is running).
- **Hierarchy Browser** - The viewer to show the Hierarchical Structure of the design with ability to control which waveforms to be shown in the waveform viewer. 
- **Per-Instance Waveforms** — Right-click any instance in the Hierarchy Browser and choose **Add to Waveform** to scope the plotted signals to just the parts of the design you care about.
- **Bus Signals** — Multi-bit signals are drawn as buses, with a Decimal / Hex / Binary radix selector in the waveform panel.
- **Hydra CLI** — The CLI button in the waveform opens the bundled Hydra CLI in a terminal, attached to the running simulation (needs any add-on).

Compiling, simulating and the RTL Assistant need a free Hydra account: the first time, Hydra asks you to sign in.

---

## Project Configuration (hydra.yaml)

Hydra is driven by a single `hydra.yaml` file. **Nothing runs without it** — Run Simulation,
Compile Workspace and the RTL Assistant all stop and offer to open it until it is configured.

### Where it lives

Hydra looks for it in this order:

1. `hydra.yaml` in your workspace root.
2. `hydra.yaml` in the directory of the Verilog file you are editing.
3. Neither found → Hydra **generates one** next to the Verilog file you are editing, and
   prompts you to fill it in.

The directory holding `hydra.yaml` is the project anchor: relative `sources:` paths resolve
against it, and the simulation database (`hydra.db`) is always created beside it.

### The two fields you must set

| Field | Why it is required |
|---|---|
| `sources:` | Must resolve to at least one `.v` / `.sv` file — this is your design. |
| `working_hierarchy` | The top-level instance to elaborate. It is what the Hierarchy Browser roots at and what the waveform plots. |

Leaving `working_hierarchy` empty loads nothing rather than guessing a top module, so set it
before your first run.

### `sources:` entry forms

| Entry | Meaning |
|---|---|
| `./path/to/file.v` | a single file |
| `./path/to/dir/` | all `.v`/`.sv` directly in that directory |
| `./path/to/dir/*` | the above, plus one level into sub-directories |
| `"!./path/to/file.v"` | exclude a specific file |
| `"!./path/to/dir/"` | exclude everything collected from a directory |

Only `.v` and `.sv` files are collected; all other types are ignored. Duplicate paths are
deduplicated, and exclusions are always applied after every inclusion regardless of order.
Absolute paths are accepted verbatim and may point anywhere on disk.

### Viewer settings

| Field | Default | Purpose |
|---|---|---|
| `start_time` | `0` | Simulation viewport start time: where the replay starts. The run is still recorded from time 0. |
| `time_unit` | `ns` | One of `fs`, `ps`, `ns`, `us`, `ms`, `s` |
| `waveform_window_size` | `-1` | Initial visible window width; `-1` = full timeline |
| `max_frozen_windows` | `5` | Frozen waveform panels kept across re-runs (oldest discarded first); `0` = none, `-1` = unlimited |

`start_time` and `waveform_window_size` take a plain number in `time_unit`, or a time with its
own unit such as `"500 ns"`; a time that is not a whole number of `time_unit` is rounded, with a warning.

Any field that is missing or holds an invalid value falls back to its default with a warning —
it never fails the run.

### How the other keys work

Every key below is optional: leave it out and its default applies. **Simulation keys** set how
hydra.node runs the design; **compiler keys** set how the sources are read, checked and elaborated.

| Value form | Example | Meaning |
|---|---|---|
| true / false | `lint_only: true` | on; `false` turns it off |
| value | `std: 1800-2017` | one setting |
| list | `include_dirs: [./inc, ./common]` | several settings; a single value also works |
| map | `defines: {SIM: , STEP: 2}` or `["STEP=2", "SIM"]` | name–value pairs; an empty value sets the name alone |

- **Aliases:** where a key has another spelling, both work; if both are given, the later one wins, with a warning.
- **Paths** are relative to the folder holding `hydra.yaml`.
- **Unknown keys** are ignored with a warning.
- `db_path` is always `hydra.db` next to `hydra.yaml`, and `base_dir` is always the folder holding `hydra.yaml`; setting either is ignored with a warning.

### Simulation keys

| Key | Value | What it does | Aliases |
|---|---|---|---|
| `max_sim_time` | number, or time with unit | Stop time (default `1000`). A plain number is in `time_unit`; `"100us"` carries its own unit. Resolved against `` `timescale ``; `0` means no limit. | `max_time`, `stop_time` |
| `max_sim_cycles` | number | Halts after N cycles (default `5000`). A halt leaves a `hydra.core` to resume from. | `max_cycles` |
| `record_start` | number, or time with unit | Records steps only from this time; nothing earlier exists (the run is then not recorded from time 0). A `start_time` before it is raised to it, with a warning. See [Recording part of a run](#recording-part-of-a-run-record_start-and-record_end). | `record_from` |
| `record_end` | number, or time with unit | Records up to this time, and the simulation stops there. Needs `record_start`; alone it is ignored with a warning and the whole run is recorded. | `record_to` |
| `max_delta_cycles` | number | Delta cycles allowed per time step before the run stops as a zero-delay loop. Default `1000`. | `max_delta` |
| `two_state` | true / false | `true` simulates 2-state; `false` simulates 4-state when the add-on is available. | |
| `logic4_path` | path | Ignored in VS Code, with a warning: Hydra loads the 4-state add-on itself when it is installed. | `logic4` |
| `gate_path` | path | Where to find the gate-level add-on. | `gate` |
| `svinterp_path` | path | Where to find the SystemVerilog interpreter add-on; `off` keeps it unloaded. | `svinterp` |
| `log_file` | path | Receives `$display` / `$monitor` output. Default `hydra_sim_console.txt` next to `hydra.db`. | `log` |
| `waves` | true / false | No effect: hydra.node always records the timeline. | |
| `verbose` | true / false | Kernel progress messages go to stderr during elaboration. | |
| `quiet` | true / false | Drops those messages. | |
| `plusargs` | list | Values the design tests with `$test$plusargs` / `$value$plusargs`. `[vcd, seed=5]` makes `$test$plusargs("vcd")` true and lets `$value$plusargs("seed=%d", s)` read 5. | |

Changing a source or included file, any compiler key, `two_state`, `gate_path`, `svinterp_path`,
`plusargs`, `record_start` or `record_end` changes the design fingerprint, so an existing
`hydra.core` is not resumed.

### Recording part of a run (record_start and record_end)

By default every step from time 0 is recorded in `hydra.core`, which can take a lot of disk
space on a long run. To record only the part you want to look at, set a record range:

```yaml
time_unit: ns
record_start: 93us      # record from here; nothing before it is recorded
record_end: 124us       # stop recording, and the simulation, here
max_sim_time: 0         # no other time limit
max_sim_cycles: 250     # clock cycles per recorded window
```

The design is still simulated from time 0, so its state at `record_start` is correct. The
waveform opens at `record_start` (or at `start_time`, if that is later), and you cannot step or
seek to a time before `record_start`.

| You set | What is recorded | Where the simulation stops |
|---|---|---|
| neither | everything from time 0 | `$finish` or `max_sim_time` |
| `record_start` only | from `record_start` on | `$finish` or `max_sim_time` |
| both | from `record_start` to `record_end` | `record_end`, if nothing stops it earlier |
| `record_end` only | everything: `record_end` is ignored, with a warning | `$finish` or `max_sim_time` |

- **Values:** a plain number is in `time_unit`; `"93us"` carries its own unit. A design without a
  `` `timescale `` needs plain numbers.
- **`max_sim_time` still applies.** Its default is `1000`, so raise it past the range, or set it to
  `0`. If the simulation stops before `record_start`, nothing is recorded.
- **`max_sim_cycles` counts only recorded cycles.** The first window starts at `record_start`;
  stepping or seeking past a window simulates the next one, up to `record_end`.
- **`start_time`** before `record_start` is raised to `record_start`, with a warning.
- **`record_end`** must be later than `record_start`; otherwise it is ignored.
- **Console output is not limited by the range:** `$display` text from before `record_start` is
  still written to `hydra_sim_console.txt`.
- **Changing either key** makes the next run start again from time 0.

For a complete example, see `picorv32_hydra` in
[Hydra-Sim-Studio-Examples-and-Support](https://github.com/kausmaus/Hydra-Sim-Studio-Examples-and-Support):
it records 31 µs of a RISC-V firmware run.

### Compiler keys

#### Language and preprocessor

| Key | What it does | Aliases |
|---|---|---|
| `std` | Language standard. | |
| `include_dirs` | Folders searched for `` `include `` files. | `incdir`, `include_directory` |
| `isystem_dirs` | Folders searched for system includes. | `isystem` |
| `disable_local_includes` | Stops searching the including file's own folder first. | |
| `defines` | Macros, e.g. `{WIDTH: 8, SIM: }`. | `define`, `define_macro` |
| `undefines` | Macros to undefine. | `undefine`, `undefine_macro` |
| `max_include_depth` | How deep includes may nest. | |
| `libraries_inherit_macros` | Library files see the main files' macros. | |
| `enable_legacy_protect` | Honours `` `protect `` / `` `endprotect `` regions. | |
| `translate_off_format` | Comment pragmas that hide code, such as `pragma,translate_off,translate_on`. | |
| `map_keyword_version` | Parses chosen files with an older keyword set, e.g. `1364-2005+legacy.v`. | |
| `cmd_ignore` | Settings inside `command_files` to skip, with how many values each takes, so files written for other tools still load. | |
| `cmd_rename` | Settings inside `command_files` to read as a different, known setting. | |
| `ignore_directive` | Unknown, tool-specific compiler directives to skip instead of reporting an error. | |

#### Parsing, compilation units and limits

Raise a limit only when an error names it.

| Key | What it does |
|---|---|
| `single_unit` | Treats all sources as one compilation unit: macros and `` `timescale `` carry across files. |
| `compilation_units` | Files parsed as their own unit. |
| `threads` | Threads used for parsing and checking. |
| `max_parse_depth` | Parser nesting limit. |
| `max_lexer_errors` | Errors in one file before the compiler gives up on it. |
| `max_hierarchy_depth` | Instance hierarchy depth limit. |
| `max_generate_steps` | Generate-block evaluation step limit. |
| `max_constexpr_depth` | Constant-function call depth limit. |
| `max_constexpr_steps` | Constant-evaluation step limit. |
| `constexpr_backtrace_limit` | Frames shown when constant evaluation fails. |
| `max_instance_array` | Largest instance array allowed. |
| `max_udp_coverage_notes` | UDP coverage notes reported. |

#### Language rules and relaxations

These loosen the compiler's strict reading of the standard, for code written for other tools.

| Key | What it does | Aliases |
|---|---|---|
| `compat` | Behaves like another tool, e.g. `vcs`. | |
| `timing` | Which delay of min:typ:max to use: `min`, `typ` or `max`. | |
| `timescale` | Default timescale for files without one. | |
| `allow_use_before_declare` | Names may be used before they are declared. | |
| `ignore_unknown_modules` | Instances of undefined modules are not errors. | |
| `relax_enum_conversions` | Allows implicit conversions to enum types. | |
| `relax_string_conversions` | Allows implicit conversions between strings and integers. | |
| `allow_hierarchical_const` | Hierarchical references in constant expressions. | |
| `allow_toplevel_iface_ports` | Top modules may have interface ports. | |
| `allow_recursive_implicit_call` | Recursive calls to functions without parentheses. | |
| `allow_bare_value_param_assignment` | Allows `#5` for `#(5)`. | `allow_bare_value_param_assigment` |
| `allow_self_determined_stream_concat` | Streaming concatenations in self-determined contexts. | |
| `allow_merging_ansi_ports` | ANSI port declarations merged with later net/variable declarations. | |
| `allow_genblk_reference` | References to unnamed generate blocks as `genblkN`. | |
| `allow_virtual_iface_with_override` | Virtual interfaces on interfaces whose parameters are overridden. | |
| `disallow_refs_to_unknown_instances` | References into unknown module instances are errors. | |
| `lint_only` | Checks the design without needing a top to simulate. | |
| `disable_instance_caching` | Elaborates every instance separately; slower, meant for debugging the compiler. | |

#### Design selection, files and libraries

| Key | What it does | Aliases |
|---|---|---|
| `top` | Top module(s). Without it the compiler picks the uninstantiated modules. | |
| `params` | Overrides top-level parameters, e.g. `{WIDTH: 16}`. | `parameters` |
| `library_order` | Order in which libraries are searched. | |
| `default_lib_name` | Library that sources belong to by default. | |
| `libfiles` | Library files whose modules are used only if instantiated. | `libfile` |
| `libdirs` | Folders searched for missing modules: `foo` is looked up as `foo` plus a `libexts` extension. | `libdir` |
| `libexts` | Extensions tried in `libdirs`. | `libext` |
| `libmaps` | Library map files. | `libmap` |
| `exclude_exts` | Extensions of files to leave out. | `exclude_ext` |
| `command_files` | Files listing more sources and settings; paths inside are relative to the folder the run starts in. | |
| `command_files_relative` | The same, with paths relative to the file itself — usually what a project wants. | |

Files from `command_files`, `command_files_relative`, `libfiles` and `compilation_units` count as
sources in the design fingerprint, so editing them stops an old `hydra.core` from being resumed.

#### Raw compiler arguments

| Key | What it does |
|---|---|
| `compile_args` | Compiler command-line arguments passed as written, after the ones the keys above produce. Use it for an option that has no key. |
| `extra_args` | The same as `compile_args`. |

#### Diagnostics

| Key | What it does | Aliases |
|---|---|---|
| `warnings` | Turns warnings on or off, e.g. `[no-unused]`; `[error]` makes all warnings errors. | `warning` |
| `suppress_warnings` | Paths whose warnings are hidden. | |
| `suppress_macro_warnings` | Paths whose macro-expansion warnings are hidden. | |
| `error_limit` | Errors reported before stopping; `0` means no limit. | |
| `color_diagnostics` | Coloured output. | |
| `diag_column` | Shows column numbers. | |
| `diag_column_unit` | Column counting: `byte` or `display`. | |
| `diag_location` | Shows file locations. | |
| `diag_source` | Shows the source line with a caret. | |
| `diag_option` | Shows the option that controls each warning. | |
| `diag_include_stack` | Shows the include stack. | |
| `diag_macro_expansion` | Shows macro expansions. | |
| `diag_abs_paths` | Absolute paths in messages. | |
| `diag_hierarchy` | Instance paths in messages: `always`, `never` or `auto`. | |
| `diag_json` | Writes diagnostics to a JSON file; `-` means stdout. | |

#### Dependency files and data-flow analysis

| Key | What it does |
|---|---|
| `all_deps` | Writes every file the design depends on. |
| `include_deps` | Writes the included files only. |
| `module_deps` | Writes the module files only. |
| `depfile_target` | Writes make rules with this target. |
| `depfile_trim` | Leaves out files the design does not use. |
| `depfile_sort` | Sorts the dependency list. |
| `dfa_unique_priority` | Data-flow analysis honours `unique` / `priority` case. |
| `dfa_four_state` | Data-flow analysis treats `x` / `z` as distinct values. |
| `allow_multi_driven_locals` | Locals driven from several procedures are not errors. |
| `allow_dup_initial_drivers` | Several initial drivers of one signal are not errors. |
| `max_case_analysis_steps` | Step limit for case analysis. |
| `max_loop_analysis_steps` | Step limit for loop analysis. |

### Example

```yaml
sources:
  - ./counter.v
  - ./rtl/
  - "!./rtl/scratch.v"
command_files_relative: [rtl/files.f]   # more sources, paths relative to files.f

# compiler
include_dirs: [./inc]
defines: {SIM: , WIDTH: 8}
std: 1800-2017
top: tb_counter
params: {WIDTH: 16}
timescale: 1ns/1ps        # for files without a `timescale
warnings: [no-unused]
libdirs: [./cells]
libexts: [.v, .sv]

# simulation
working_hierarchy: "tb_counter"   # top-level instance (REQUIRED before simulation)
start_time: 0
time_unit: ns
max_sim_time: 2us         # its own unit; a plain number would be in time_unit
max_sim_cycles: 100000
# record_start: 500ns     # record only from this time (default: from 0)
# record_end: 1500ns      # ... up to this time, where the simulation stops; needs record_start
max_delta_cycles: 2000
two_state: false          # 4-state when the add-on is available
log_file: sim.log
plusargs: [vcd, seed=5]   # the design sees vcd and seed=5 through $test$plusargs / $value$plusargs

# viewer
waveform_window_size: -1  # initial visible window width (time units); -1 = full timeline
max_frozen_windows: 5     # frozen waveform windows kept across restarts; 0 = none, -1 = unlimited
```

---

## Getting Started

1. Open a `.v` Verilog (or `.sv` SystemVerilog) file in VS Code, and sign in to your Hydra account when asked.
2. Press **Compile Workspace** (see keybindings below) or click the Hydra icon on the left primary sidebar to show up the hierarchy browser and click on "Compile workspace" button.

<p align="center">
     <img src="https://www.rrlogic.co.in/images/HydraCompile.gif" width="600" height="350" style="border:2px solid #ccc; border-radius:4px;"/><br/>
     <small><em>Compiling Workspace</em></small><br/>
</p>

3. If a hydra.yaml file is not present then compile does not proceed but a default hydra.yaml is created and prompted to be filled by the extension.
4. Fill in `sources:` and `working_hierarchy`, then compile again — see [Project Configuration](#project-configuration-hydrayaml) above for every field and the `sources:` entry forms.

<p align="center">
  <img src="https://www.rrlogic.co.in/images/HydraBrowsing.gif" width="600" height ="350" style="border:2px solid #ccc; border-radius:4px;"/><br/>
  <small><em>Hierarchy Browser</em></small><br/>
</p>

5. Press **Run Simulation** (see keybindings below) or click on play icon in the top right corner of the file window.

<p align="center">
     <img src="https://www.rrlogic.co.in/images/HydraStartSimulation.gif" width="600" height="350" style="border:2px solid #ccc; border-radius:4px;"/><br/>
     <small><em>Running Simulation</em></small><br/>
</p>

6. The waveform panel opens automatically in a new window.

<p align="center">
     <img src="https://www.rrlogic.co.in/images/HydraWaveform.gif" width="600" height="350" style="border:2px solid #ccc; border-radius:4px;"/><br/>
     <small><em>Waveform Panel</em></small><br/>
</p>

7. Use **Step Forward** / **Step Backward** to navigate the timeline.
8. Press **Exit Replay** to clear all highlights and reset state.
9. Press **Open RTL Assistant** to start the AI chat panel — it also opens on its own when a Verilog file is already open.

---

## Commands & Keybindings

| Title | Linux | macOS | Windows |
|-------|---------|---------|---------|
| Run Simulation |`Ctrl+Shift+F9` | `cmd+Shift+s` | `Ctrl+Shift+F9` |
| Step Forward | `Ctrl+Shift+F10` | `cmd+shift+f` | `Ctrl+Shift+F10` |
| Step Backward | `Ctrl+Shift+F11`| `cmd+shift+a` | `Ctrl+Shift+F11` |
| Exit Replay | `Ctrl+Shift+F12`  | `cmd+shift+2` | `Ctrl+Shift+F12` |
| Open RTL Assistant | `Ctrl+Shift+J` | `cmd+shift+j` | `Ctrl+Shift+J` |
| Compile Workspace | `Ctrl+Shift+F8` | `cmd+shift+8` | `Ctrl+Shift+F8` |

> **Linux note:** Simulation commands use function keys to avoid conflicts with `Ctrl+Alt` / AltGr key combinations common on Linux desktop environments.

All commands are also available via the Command Palette (`Ctrl+Shift+P`). Run, step and exit keybindings require editor focus (`editorTextFocus`); Open RTL Assistant and Compile Workspace work from anywhere.

You can rebind any command via **File → Preferences → Keyboard Shortcuts**.

These Command Palette commands have no keybinding:

| Title | What it does |
|---|---|
| Hydra: Run Next Simulation Window | A run stopped at `max_sim_cycles` simulates one more window, and the replay jumps to its first new step |
| Hydra: Open CLI | Opens the bundled Hydra CLI in a terminal, attached to the current simulation (needs any add-on) |
| Hydra: Manage Add-ons | Lists the add-ons and what your account owns |
| Hydra: Refresh Add-ons | Re-checks your account and installs the add-ons it owns |
| Hydra: Sign In / Hydra: Sign Out | Your Hydra account; also on the Hydra item in the status bar |

The Hierarchy Browser adds a few more commands that have no keybinding:

| Title | Where |
|---|---|
| Set as Current Working Hierarchy | right-click an instance |
| Add to Waveform | right-click an instance |
| Remove from Waveform | right-click an instance already added |
| Search Instance | Hierarchy view title bar |
| Refresh Hierarchy | Hierarchy view title bar |
| Go to Parent Hierarchy | Hierarchy view title bar |

The three right-click actions and Go to Parent Hierarchy are intentionally not in the Command
Palette — they act on the Hierarchy view.

---

## Editor Decorations

At each simulation step, lines in the active editor are highlighted by their event queue:

| Color | Queue | Meaning |
|-------|-------|---------|
| 🔴 Red | Active | Currently executing statements |
| 🟠 Orange | Inactive | Scheduled later in the same time step |
| 🔵 Cyan | NBA | Non-blocking assignment updates |
| 🟢 Green | Monitor | `$monitor` / `$display` callbacks |
| 🟡 Yellow | Future | Events scheduled at a future simulation time |
| ⚪ White | Reactive | SystemVerilog processes (programs, UVM benches) run in the Reactive region; shown only on runs that have them |

Additional inline annotations appear automatically:

- **Simulation time** — shown once below the module header line (`// Simulation Time = N`).
- **Signal values** — current value shown next to each signal declaration (`// Value=0`; `x`, `z`, or bit by bit such as `4'b10xz` when only some bits are unknown).
- **When / Current markers** — each queued line annotated with its scheduled time (`// When=N`).
- **Reactive records** — each Reactive line shows what ran there (`// Reactive: …`); hover it to see every record with its process.

Files the simulation steps through but that are not listed under `sources:`, such as included
`.svh` / `.vh` headers, are highlighted and annotated too.

---

## Waveform Viewer

Running a simulation opens a **Hydra Live Waveform** panel in a separate VS Code window. The panel:

- Updates automatically as you step forward or backward.
- Is retained when hidden — navigating away and back does not require a reload.
- Is **frozen in place** (title changes to "Hydra Waveform (Frozen)") when you re-run the simulation, so you can compare the old and new runs side by side.
- Plots all accumulated signal transitions over the full simulation time axis.

With the [4-State](https://hydrasim.ai/addons/four_state) add-on, the run opens the advanced
**Hydra Waveform** page instead: it shows `x` / `z` values, a structure lane that traces how a
signal is connected, and its own shortcut list behind the `i` button.

### Panel controls

| Control | Action |
|---|---|
| `◀` / `▶` | Step backward / forward |
| Transition jumps | Move to the previous / next value change of the selected signal |
| Edge jumps | Move to the previous / next rising or falling edge (disabled for multi-bit buses) |
| Zoom out / in | Also `Ctrl+-` and `Ctrl+=` |
| Fit | Reset the zoom to the default framing — `Ctrl+0` |
| Show hidden signals | Appears once you hide a signal; brings the hidden ones back |
| CLI | Opens the bundled Hydra CLI attached to this run (needs any add-on) |
| `✕` | Exit replay |
| **Time** | Type a time and press Enter to jump to the first step at or after it. Past the end of a run stopped at `max_sim_cycles`, the next windows are simulated first |
| `m` | Drop a measurement marker at the hovered time |
| `n` or `Escape` | Clear the marker |
| **Radix** | Decimal / Hex / Binary — appears when the panel has at least one multi-bit signal |

Drag the canvas to pan, and `Ctrl`+scroll to zoom around the pointer. Select a signal and drop
a marker to enable the jump buttons. Drag a signal's name to reorder it (or `Alt+↑` / `Alt+↓`
on the selected one), and hover it and click `✕` (or press `Delete`) to hide it. Below the plot,
a **Signals** table lists each signal with its value, source and triggers, with a hide / show
toggle per row, and a **Queues** table lists the event queues — clicking an entry jumps the
editor to that source line.

## Hierarchy Browser

Click the Hydra icon in the activity bar to open the **Hierarchy** view. Compile Workspace
populates it, rooted at your `working_hierarchy`.

- Each row shows the **instance name**, with its **module** dimmed beside it.
- Click a node to open its file and select the whole instantiation block.
- Right-click a node to re-root the tree (**Set as Current Working Hierarchy**) or to control
  which signals the waveform plots (**Add to Waveform** / **Remove from Waveform**).
- The title bar has search, refresh, go-to-parent and collapse-all buttons.

## RTL Assistant

Ask the RTL Assistant to explain your design, generate Verilog, or show you how to use Hydra Sim Studio. When it is invoked, compilation takes place according to the project configuration in the **hydra.yaml** file.

You can also ask it about your simulation results. See [Debugging your simulation](#debugging-your-simulation).

- Opens automatically when a Verilog file is already open; `Ctrl+Shift+J` toggles it.
- Send with `Ctrl+Enter`. Typing `/` offers the `/debug` command.
- The `+` button attaches a PDF or an image to your question.
- Compile errors appear as clickable `file, line` links that jump straight to the problem.
- Answers come from Hydra AI, a hosted model: there is nothing to download and no GPU
  requirement. On first open the extension sets up a small Python environment (Python 3.10+)
  in the background.
- Free accounts get a daily Hydra AI allowance; the Hydra AI plan raises it. A bar under the
  panel header shows today's usage and when it resets (midnight India time).
- On the free plan, a banner offers **Get Hydra AI**, which opens the add-ons list.

## Debugging your simulation

Ask about your simulation in the same chat panel. It uses the [Hydra CLI](https://hydrasim.ai/cli), which is built into the extension and unlocked with any add-on.

1. Open your project in VS Code and open the Hydra chat panel.
2. Run your simulation.
3. Ask your question. Start a message with `/debug` to send it straight to your simulation data.

Typing `hydra_cli --mcp` in a VS Code terminal opens the chat panel in the focused window.

| You can ask about | Example |
|---|---|
| Signal values and changes | `what is the value of count at 30 ns?` |
| Waveforms | `waveform of a and b in module counter` |
| Event queues | `show the NBA queue at 25 ns` |
| Design structure | `list the signals in module counter` |
| Drivers and loads | `what drives a in module counter?` |
| Races and glitches | `/debug any races?` |

- A time written without a unit is read in your design's time unit.
- If a name matches more than one signal or instance, the assistant asks which one you mean. Adding `in module <name>` narrows it.
- On large designs, name the signals you want: a request that returns too much data is refused.
- Assertion results and tracing the origin of `x` values are not supported yet.
- To answer, the relevant design names and simulation data are sent to the hosted Hydra AI service.


## Workflow Overview

```
Open .v file 
     ↓
Edit hydra.yaml with desired configuration ───────────────────────┐
     │                 |                                          ↓
     |                 |                  Open hierarchy browser in left pane and Compile Workspace
     |                 |                                           ↓
     |                 |                  navigate design hierarchy through the hierarchy browser
     |                 |                                      
     |                 |
     |                 └───────────────────────┐
     |                                         ↓
     │                         Open RTL Assistant in the top right in the 
     │                              verilog active file window
     │                                         ↓
     │                  Explain the design, generate Verilog, get help with Hydra
     │                  (simulation questions: ask with /debug)
     ↓ 
Run Simulation  ──────────────────────────────────────────────────┐
     ↓                                                            │
Waveform panel opens (new window)                        Re-run freezes old panel
     ↓
First frame applied → editor decorations + inline annotations
     ↓
Step Forward / Step Backward  ←──────────────────────────────────-┐
     ↓                                                            │
Editor decorations update + waveform updates                      │
     ↓                                                            │
Exit Replay → decorations cleared, legend hidden, waveform closed─┘



```

## License

See the repository root for license information.