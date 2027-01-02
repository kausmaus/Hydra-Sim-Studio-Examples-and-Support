// pico_ifs.svh - the four interfaces between the UVM bench and the gate-level picorv32_axi.
// Included by tb_top.sv (Hydra collects only .v/.sv sources; this file comes in through `include).

// AXI4-lite: the CPU is the master, the UVM axi_slave_agent is the slave (it replaces axi4_memory
// of testbench.v). The dbg_* signals carry no protocol meaning: the UVM driver writes them so the
// waveform shows which UVM sequence item the CPU is fetching right now.
interface axi_if (input logic clk, input logic resetn);
  // write address / write data / write response
  logic        awvalid, awready;
  logic [31:0] awaddr;
  logic [ 2:0] awprot;
  logic        wvalid, wready;
  logic [31:0] wdata;
  logic [ 3:0] wstrb;
  logic        bvalid, bready;
  // read address / read data
  logic        arvalid, arready;
  logic [31:0] araddr;
  logic [ 2:0] arprot;   // arprot[2] = 1: instruction fetch
  logic        rvalid, rready;
  logic [31:0] rdata;

  // --- debug view of the UVM stimulus (waveform only) ---
  logic [31:0]     dbg_item_no;      // number of the sequence item being fetched (0 = none)
  logic [31:0]     dbg_instr;        // its 32-bit encoding, as put on rdata
  logic [31:0]     dbg_fetch_addr;   // the address the CPU fetched it from
  logic [8*24-1:0] dbg_instr_ascii;  // its disassembly, e.g. "ADD x3,x1,x2" (ASCII, left aligned)

  // monitors sample here: the values just before each rising edge, as the CPU sees them
  // the driver samples at the same moment, and drives `GATE_IN_DELAY_PS after the edge, as the
  // flip-flops of a neighbouring chip would
  clocking drv_cb @(posedge clk);
    default input #1step output #`GATE_IN_DELAY_PS;
    input  awvalid, awaddr, wvalid, wdata, wstrb, bready, arvalid, araddr, arprot, rready;
    output awready, wready, bvalid, arready, rvalid, rdata;
  endclocking
  clocking mon_cb @(posedge clk);
    default input #1step;
    input awvalid, awready, awaddr, wvalid, wready, wdata, wstrb, bvalid, bready;
    input arvalid, arready, araddr, arprot, rvalid, rready, rdata;
  endclocking
endinterface

// Interrupt lines into the CPU and the end-of-interrupt vector out of it.
interface irq_if (input logic clk, input logic resetn);
  logic [31:0] irq;
  logic [31:0] eoi;
  clocking mon_cb @(posedge clk);
    default input #1step;
    input eoi;
  endclocking
  clocking drv_cb @(posedge clk);
    default output #`GATE_IN_DELAY_PS;
    output irq;
  endclocking
endinterface

// picorv32's trace port (ENABLE_TRACE) and its trap output.
// trace_data[35:32]: 4'b0001 branch target, 4'b0010 memory address, 4'b1000 inside an IRQ handler;
// trace_data[31:0]: the value (a register write-back value, a branch target or an address).
interface trace_if (input logic clk, input logic resetn);
  logic        trace_valid;
  logic [35:0] trace_data;
  logic        trap;
  clocking mon_cb @(posedge clk);
    default input #1step;
    input trace_valid, trace_data, trap;
  endclocking
endinterface

// When the CPU's outputs settle: for each group, the time from a clock edge to the last change
// before the next one (0: no change in that cycle). Updated at every rising edge, for the cycle
// that just ended. The waveform shows the values; timing_monitor keeps the worst.
interface timing_if (input logic clk, input logic resetn,
                     input logic [ 4:0] ctl,     // awvalid wvalid bready arvalid rready
                     input logic [66:0] addr,    // awaddr araddr arprot
                     input logic [35:0] data,    // wdata wstrb
                     input logic [69:0] trace);  // trace_valid trace_data trap eoi
  integer t_edge = 0, t_ctl = 0, t_addr = 0, t_data = 0, t_trace = 0;   // ps
  integer period_ps = 0, settle_ctl = 0, settle_addr = 0, settle_data = 0, settle_trace = 0;
  integer timing_violations = 0;   // counted by the flip-flop models (cells/ice40_cells.v)
  always @(ctl)   t_ctl   = $time;
  always @(addr)  t_addr  = $time;
  always @(data)  t_data  = $time;
  always @(trace) t_trace = $time;
  always @(posedge clk) begin
    settle_ctl   = t_ctl   > t_edge ? t_ctl   - t_edge : 0;
    settle_addr  = t_addr  > t_edge ? t_addr  - t_edge : 0;
    settle_data  = t_data  > t_edge ? t_data  - t_edge : 0;
    settle_trace = t_trace > t_edge ? t_trace - t_edge : 0;
    period_ps    = $time - t_edge;
    t_edge       = $time;
  end
  clocking mon_cb @(posedge clk);
    default input #1step;
    input ctl;
  endclocking
endinterface
