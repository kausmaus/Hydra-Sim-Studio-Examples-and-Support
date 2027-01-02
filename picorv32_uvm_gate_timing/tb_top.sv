// tb_top.sv - UVM testbench top for the gate-level picorv32_axi with cell delays (Hydra Sim Studio).
//
//   +UVM_TESTNAME=gate_instr_stream_test   UVM sequences write the program, instruction by instruction
//   +UVM_TESTNAME=gate_hello_test          firmware/hello.hex prints "hello world"
//   +UVM_TESTNAME=gate_irq_test            firmware/irq.hex; UVM pulses the interrupt lines
//
// uut is not picorv32.v: it is the netlist Yosys made from it (netlist/picorv32_ice40.v), so it
// takes no parameters. They are fixed in synth.ys.
//
// Everything is in ps, like the cell models: Hydra uses one time unit for the whole design.

`timescale 1 ps / 1 ps

// clock period: hydra.yaml can define another one (Hydra's delays in modules must be constants)
`ifndef CLK_PERIOD_PS
`define CLK_PERIOD_PS 10000
`endif
// the CPU's inputs change this long after the rising clock edge
`ifndef GATE_IN_DELAY_PS
`define GATE_IN_DELAY_PS 1000
`endif

`include "uvm_pkg/uvm_pkg_all_v2020_3_1_nodpi.svh"
`include "pico_ifs.svh"
`include "pico_gate_pkg.svh"

module tb_top;
  import uvm_pkg::*;
  import pico_gate_pkg::*;

  logic clk = 0;          // not 1: X to 1 at time 0 would be a clock edge, and the timing checks would see it
  logic resetn = 0;
  initial begin           // rising edges at multiples of the period
    #(`CLK_PERIOD_PS / 2);
    forever #(`CLK_PERIOD_PS / 2) clk = ~clk;
  end
  initial begin
    repeat (20) @(posedge clk);
    resetn <= #`GATE_IN_DELAY_PS 1;
  end

  axi_if    axi (clk, resetn);
  irq_if    irqs(clk, resetn);
  trace_if  trc (clk, resetn);
  timing_if tim (clk, resetn,
                 {axi.awvalid, axi.wvalid, axi.bready, axi.arvalid, axi.rready},
                 {axi.awaddr, axi.araddr, axi.arprot},
                 {axi.wdata, axi.wstrb},
                 {trc.trace_valid, trc.trace_data, trc.trap, irqs.eoi});

  picorv32_axi uut (
    .clk            (clk),
    .resetn         (resetn),
    .trap           (trc.trap),
    .mem_axi_awvalid(axi.awvalid),
    .mem_axi_awready(axi.awready),
    .mem_axi_awaddr (axi.awaddr),
    .mem_axi_awprot (axi.awprot),
    .mem_axi_wvalid (axi.wvalid),
    .mem_axi_wready (axi.wready),
    .mem_axi_wdata  (axi.wdata),
    .mem_axi_wstrb  (axi.wstrb),
    .mem_axi_bvalid (axi.bvalid),
    .mem_axi_bready (axi.bready),
    .mem_axi_arvalid(axi.arvalid),
    .mem_axi_arready(axi.arready),
    .mem_axi_araddr (axi.araddr),
    .mem_axi_arprot (axi.arprot),
    .mem_axi_rvalid (axi.rvalid),
    .mem_axi_rready (axi.rready),
    .mem_axi_rdata  (axi.rdata),
    .pcpi_wr        (1'b0),
    .pcpi_rd        (32'b0),
    .pcpi_wait      (1'b0),
    .pcpi_ready     (1'b0),
    .irq            (irqs.irq),
    .eoi            (irqs.eoi),
    .trace_valid    (trc.trace_valid),
    .trace_data     (trc.trace_data)
  );

  // ---- a view of the CPU's insides, next to the UVM stimulus in the waveform ----
  // Flip-flop outputs, so they change 540 ps after the clock edge. x1...x31 are in block RAMs.
  wire [31:0] cpu_pc    = uut.picorv32_core.reg_pc;      // address of the instruction executing
  wire [ 7:0] cpu_state = uut.picorv32_core.cpu_state;   // 40 fetch, 20 ld_rs1, 10 ld_rs2, 08 exec,
                                                         // 04 shift, 02 stmem, 01 ldmem, 80 trap
  initial begin
    uvm_config_db#(virtual axi_if)::set(null, "*", "axi_vif", axi);
    uvm_config_db#(virtual irq_if)::set(null, "*", "irq_vif", irqs);
    uvm_config_db#(virtual trace_if)::set(null, "*", "trace_vif", trc);
    uvm_config_db#(virtual timing_if)::set(null, "*", "timing_vif", tim);
    run_test();   // the test comes from +UVM_TESTNAME
  end
endmodule
