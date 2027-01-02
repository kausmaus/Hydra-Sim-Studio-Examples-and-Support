// pico_gate_pkg.svh - UVM bench for the gate-level picorv32_axi, with cell delays.
// Included by tb_top.sv after the UVM package. Times are in ps (see tb_top.sv).
//
// What differs from a bench for the RTL:
//   - axi_slave_driver and irq_driver sample and drive through clocking blocks (drv_cb): they
//     sample 1 ps before the rising edge and drive `GATE_IN_DELAY_PS after it. An RTL bench can use
//     the falling edge, where the netlist's outputs have not settled yet.
//   - timing_monitor: settle time and slack of the CPU's outputs, and the timing violations
//   - the tests: gate_instr_stream_test, gate_hello_test and gate_irq_test, short enough for gates
//
//  pico_test (gate_instr_stream_test | gate_hello_test | gate_irq_test)
//   └─ pico_env
//       ├─ axi_slave_agent   : sequencer + driver (the CPU's memory) + monitor (AXI transfers)
//       ├─ irq_agent         : sequencer + driver (pulses irq lines) + eoi counting
//       ├─ timing_monitor    : clock-to-output time and slack, timing violations
//       ├─ trace_monitor     : picorv32's trace port -> trace_txn
//       └─ pico_scoreboard   : rv32_ref_model (tiny ISS) vs. trace port and AXI stores;
//                              console text and pass magic for the firmware test
//
// How a sequence item reaches the CPU (instr_stream_test): a sequence's finish_item() blocks
// until the CPU fetches the next new program address. The driver then takes the item, encodes
// it, stores it in the memory model and returns it on rdata. So every UVM item is one
// instruction fetch, one trace record and (for SW) one AXI write you can find in the waveform.

package pico_gate_pkg;
  import uvm_pkg::*;

  // ---------------------------------------------------------------------------------------------
  // Constants: the address map of testbench.v, kept the same here
  // ---------------------------------------------------------------------------------------------
  localparam bit [31:0] MEM_BYTES    = 128 * 1024;
  localparam bit [31:0] CONSOLE_ADDR = 32'h1000_0000;   // a store here prints a character
  localparam bit [31:0] MAGIC_ADDR   = 32'h2000_0000;   // 123456789 stored here = tests passed
  localparam bit [31:0] MAGIC_VALUE  = 32'd123456789;
  localparam bit [31:0] DATA_BASE    = 32'h0000_8000;   // data area of the instruction tests
  localparam bit [31:0] EBREAK_WORD  = 32'h0010_0073;

  // registers the instruction tests reserve (set once by init_seq, never randomized)
  localparam int R_MAGIC   = 29;   // x29 = MAGIC_ADDR
  localparam int R_CONSOLE = 30;   // x30 = CONSOLE_ADDR
  localparam int R_DATA    = 31;   // x31 = DATA_BASE
  localparam int R_LAST    = 28;   // random code uses x1..x28

  typedef enum int {
    OP_ADD, OP_SUB, OP_SLL, OP_SLT, OP_SLTU, OP_XOR, OP_SRL, OP_SRA, OP_OR, OP_AND,
    OP_ADDI, OP_SLTI, OP_SLTIU, OP_XORI, OP_ORI, OP_ANDI, OP_SLLI, OP_SRLI, OP_SRAI,
    OP_LUI, OP_LW, OP_SW, OP_EBREAK,
    BUS_FETCH, BUS_LOAD, BUS_STORE     // not instructions: bus accesses of a program from firmware/
  } rv_op_e;

  typedef enum int { MODE_INSTR_STREAM, MODE_FIRMWARE } pico_mode_e;

  // ---------------------------------------------------------------------------------------------
  // Configuration shared by every component (set by the test, read through uvm_config_db)
  // ---------------------------------------------------------------------------------------------
  class pico_cfg extends uvm_object;
    `uvm_object_utils(pico_cfg)
    pico_mode_e mode = MODE_INSTR_STREAM;
    int min_latency = 0;      // AXI wait states the slave inserts before each ready / valid
    int max_latency = 0;
    int inject_bug_item = 0;  // +inject_bug=N: corrupt item N on its way to the CPU; -1 (+inject_bug):
                              // the first ADD (demo_seq's ADD x3,x1,x2); 0: off
    int max_cycles = 200000;  // the test gives up (UVM_ERROR) after this many clock cycles
    string firmware_file = "firmware/hello.hex";
    int output_setup_ps = 500; // +output_setup_ps=N: what the next chip needs before the clock edge
    // set by the components while the test runs
    bit    passed_magic;       // 123456789 was stored to 0x2000_0000
    int    console_lines;
    function new(string name = "pico_cfg"); super.new(name); endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // One RISC-V instruction = one sequence item
  // ---------------------------------------------------------------------------------------------
  class rv_instr_item extends uvm_sequence_item;
    `uvm_object_utils(rv_instr_item)

    // the instruction
    rv_op_e    op;
    bit [4:0]  rd, rs1, rs2;
    int        imm;       // I-type: the 12-bit immediate, sign-extended; LUI: the upper 20 bits
    // filled in by the driver when the CPU fetches the item
    int        item_no;
    bit [31:0] addr;
    bit [31:0] data;      // BUS_* items only: what was read or written

    // Random knobs. Each has its own independent constraint and post_randomize() builds the
    // instruction from them. (Hydra's svinterp solver does not yet solve conditional
    // constraints such as "if (op == OP_LUI) imm inside {...}", nor rand enums, so the usual
    // "rand rv_op_e op; constraint { if (op ...) ... }" form is avoided on purpose.)
    rand int unsigned op_sel;              // index into rv_op_e
    rand bit [4:0]    rd_sel, rs1_sel, rs2_sel;
    rand bit [11:0]   imm12;               // I-type immediate / shift amount (low 5 bits)
    rand bit [19:0]   imm20;               // LUI immediate
    rand bit [5:0]    word_sel;            // LW / SW: word 0..63 of the data area

    // random code: any RV32I op of the list but EBREAK; x1..x28 only, so the reserved base
    // registers x29..x31 survive
    constraint c_sel {
      op_sel  inside {[OP_ADD:OP_SW]};
      rd_sel  inside {[1:R_LAST]};
      rs1_sel inside {[0:R_LAST]};
      rs2_sel inside {[0:R_LAST]};
    }

    function void post_randomize();
      op  = rv_op_e'(op_sel);
      rd  = rd_sel;
      rs1 = rs1_sel;
      rs2 = rs2_sel;
      case (op)
        OP_SLLI, OP_SRLI, OP_SRAI: imm = imm12[4:0];
        OP_LUI:                    imm = imm20;
        OP_LW, OP_SW: begin        // loads and stores use the data area through x31
          imm = word_sel * 4;
          rs1 = R_DATA;
        end
        default:                   imm = is_rtype() ? 0 : {{20{imm12[11]}}, imm12};
      endcase
    endfunction

    function new(string name = "rv_instr_item"); super.new(name); endfunction

    // build a directed item (constraints off)
    static function rv_instr_item make(rv_op_e op, int rd = 0, int rs1 = 0, int rs2 = 0, int imm = 0);
      rv_instr_item it = new("dir");
      it.op = op; it.rd = rd; it.rs1 = rs1; it.rs2 = rs2; it.imm = imm;
      return it;
    endfunction

    function bit is_rtype();
      return op inside {OP_ADD, OP_SUB, OP_SLL, OP_SLT, OP_SLTU, OP_XOR, OP_SRL, OP_SRA, OP_OR, OP_AND};
    endfunction

    function bit [2:0] funct3();
      case (op)
        OP_ADD, OP_SUB, OP_ADDI:  return 3'b000;
        OP_SLL, OP_SLLI:          return 3'b001;
        OP_SLT, OP_SLTI, OP_LW, OP_SW: return 3'b010;
        OP_SLTU, OP_SLTIU:        return 3'b011;
        OP_XOR, OP_XORI:          return 3'b100;
        OP_SRL, OP_SRA, OP_SRLI, OP_SRAI: return 3'b101;
        OP_OR, OP_ORI:            return 3'b110;
        OP_AND, OP_ANDI:          return 3'b111;
        default:                  return 3'b000;
      endcase
    endfunction

    // the 32-bit RV32I encoding
    function bit [31:0] encode();
      bit [31:0] i = imm;
      bit [6:0]  f7 = (op == OP_SUB || op == OP_SRA || op == OP_SRAI) ? 7'b0100000 : 7'b0000000;
      if (is_rtype())
        return {f7, rs2, rs1, funct3(), rd, 7'b0110011};
      case (op)
        OP_SLLI, OP_SRLI, OP_SRAI: return {f7, i[4:0], rs1, funct3(), rd, 7'b0010011};
        OP_LUI:    return {i[19:0], rd, 7'b0110111};
        OP_LW:     return {i[11:0], rs1, 3'b010, rd, 7'b0000011};
        OP_SW:     return {i[11:5], rs2, rs1, 3'b010, i[4:0], 7'b0100011};
        OP_EBREAK: return EBREAK_WORD;
        default:   return {i[11:0], rs1, funct3(), rd, 7'b0010011};   // ADDI ... ANDI
      endcase
    endfunction

    // disassembly, as printed in the log and put on axi_if.dbg_instr_ascii
    function string disasm();
      string m = op.name();
      m = m.substr(3, m.len() - 1);   // drop "OP_"
      if (is_rtype())             return $sformatf("%s x%0d,x%0d,x%0d", m, rd, rs1, rs2);
      case (op)
        OP_LUI:    return $sformatf("LUI x%0d,0x%0h", rd, imm);
        OP_LW:     return $sformatf("LW x%0d,%0d(x%0d)", rd, imm, rs1);
        OP_SW:     return $sformatf("SW x%0d,%0d(x%0d)", rs2, imm, rs1);
        OP_EBREAK: return "EBREAK";
        default:   return $sformatf("%s x%0d,x%0d,%0d", m, rd, rs1, imm);
      endcase
    endfunction

    function string convert2string();
      return $sformatf("#%0d @0x%08h %-22s (0x%08h)", item_no, addr, disasm(), encode());
    endfunction

    function void do_copy(uvm_object rhs);
      rv_instr_item r;
      super.do_copy(rhs);
      $cast(r, rhs);
      op = r.op; rd = r.rd; rs1 = r.rs1; rs2 = r.rs2; imm = r.imm; item_no = r.item_no; addr = r.addr; data = r.data;
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Transactions seen by the monitors
  // ---------------------------------------------------------------------------------------------
  typedef enum int { AXI_FETCH, AXI_LOAD, AXI_STORE } axi_kind_e;

  class axi_txn extends uvm_sequence_item;
    `uvm_object_utils(axi_txn)
    axi_kind_e kind;
    bit [31:0] addr, data;
    bit [3:0]  strb;
    function new(string name = "axi_txn"); super.new(name); endfunction
    function string convert2string();
      return $sformatf("%s addr=0x%08h data=0x%08h strb=%04b", kind.name(), addr, data, strb);
    endfunction
  endclass

  class trace_txn extends uvm_sequence_item;
    `uvm_object_utils(trace_txn)
    bit [3:0]  flags;   // 0001 branch, 0010 address, 1000 in IRQ
    bit [31:0] value;
    function new(string name = "trace_txn"); super.new(name); endfunction
    function string convert2string();
      return $sformatf("%s 0x%08h", (flags[1] ? "ADDR " : flags[0] ? "BRNCH" : "WBACK"), value);
    endfunction
  endclass

  class irq_item extends uvm_sequence_item;
    `uvm_object_utils(irq_item)
    rand int unsigned line;          // which irq[] bit
    rand int unsigned delay_cycles;  // wait this long before pulsing it
    rand int unsigned pulse_cycles;  // keep it high this long
    constraint c_irq { line inside {4, 5}; delay_cycles inside {[150:250]}; pulse_cycles inside {[1:4]}; }
    function new(string name = "irq_item"); super.new(name); endfunction
    function string convert2string();
      return $sformatf("irq[%0d] for %0d cycles after %0d cycles", line, pulse_cycles, delay_cycles);
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Memory model: what the AXI slave answers with
  // ---------------------------------------------------------------------------------------------
  class pico_mem_model extends uvm_object;
    `uvm_object_utils(pico_mem_model)
    bit [31:0] mem[int];   // word index -> word
    function new(string name = "pico_mem_model"); super.new(name); endfunction

    function bit [31:0] read(bit [31:0] addr);
      int w = addr >> 2;
      return mem.exists(w) ? mem[w] : 32'h0;
    endfunction

    function void write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
      int w = addr >> 2;
      bit [31:0] old = mem.exists(w) ? mem[w] : 32'h0;
      for (int b = 0; b < 4; b++)
        if (strb[b]) old[8*b +: 8] = data[8*b +: 8];
      mem[w] = old;
    endfunction

    // the format firmware/makehex.py writes and testbench.v reads with $readmemh: one word per line
    // the folder of this source file, with its "/"
    function string source_dir();
      string f = `__FILE__;
      for (int i = f.len() - 1; i >= 0; i--)
        if (f.getc(i) == "/") return f.substr(0, i);
      return "";
    endfunction

    function int load_hex(string file);
      int fd, n, r;
      bit [31:0] w;
      fd = $fopen(file, "r");
      // VS Code does not simulate in the project's folder: look next to this file too
      if (fd == 0) fd = $fopen({source_dir(), file}, "r");
      if (fd == 0) return -1;
      n = 0;
      while (!$feof(fd)) begin
        r = $fscanf(fd, "%h\n", w);
        if (r != 1) break;
        if (w != 0) mem[n] = w;
        n++;
      end
      $fclose(fd);
      return n;
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // AXI slave agent
  // ---------------------------------------------------------------------------------------------
  typedef uvm_sequencer #(rv_instr_item) rv_sequencer;

  class axi_slave_driver extends uvm_driver #(rv_instr_item);
    `uvm_component_utils(axi_slave_driver)
    virtual axi_if vif;
    pico_cfg       cfg;
    pico_mem_model mem;
    uvm_analysis_port #(rv_instr_item) fetched_ap;   // every item the CPU fetched, in order

    bit [31:0] next_prog_addr;   // the next program address not yet given an item
    bit        prog_done;        // the EBREAK item has been fetched: no more items wanted
    int        items_fed;
    bit        bug_done;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
      fetched_ap = new("fetched_ap", this);
      if (!uvm_config_db#(virtual axi_if)::get(this, "", "axi_vif", vif)) `uvm_fatal("NOVIF", "axi_vif not set")
      if (!uvm_config_db#(pico_cfg)::get(this, "", "cfg", cfg))          `uvm_fatal("NOCFG", "cfg not set")
      if (!uvm_config_db#(pico_mem_model)::get(this, "", "mem", mem))    `uvm_fatal("NOMEM", "mem not set")
    endfunction

    task wait_cycles(int n);
      repeat (n) @(vif.drv_cb);
    endtask

    function int latency();
      return (cfg.max_latency > cfg.min_latency) ? $urandom_range(cfg.max_latency, cfg.min_latency) : cfg.min_latency;
    endfunction

    function void show_item(rv_instr_item it, bit [31:0] word);
      string s = it.disasm();
      bit [8*24-1:0] a = '0;
      for (int k = 0; k < 24 && k < s.len(); k++) a[8*(23-k) +: 8] = s[k];
      vif.dbg_item_no     = it.item_no;
      vif.dbg_instr       = word;
      vif.dbg_fetch_addr  = it.addr;
      vif.dbg_instr_ascii = a;
    endfunction

    // An instruction fetch at a new program address takes the next item from the sequencer.
    task automatic fetch_word(bit [31:0] addr, output bit [31:0] word);
      rv_instr_item it;
      if (cfg.mode == MODE_INSTR_STREAM && !prog_done && addr == next_prog_addr) begin
        seq_item_port.get_next_item(req);
        $cast(it, req.clone());
        items_fed++;
        it.item_no = items_fed;
        it.addr    = addr;
        word = it.encode();
        mem.write(addr, word, 4'hf);
        next_prog_addr = addr + 4;
        if (it.op == OP_EBREAK) prog_done = 1;
        if (cfg.inject_bug_item == it.item_no || (cfg.inject_bug_item < 0 && it.op == OP_ADD && !bug_done)) begin
          bug_done = 1;
          word = word ^ 32'h4000_0000;   // flips funct7 bit 30: ADD<->SUB, SRL<->SRA, ...
          `uvm_warning("BUG", $sformatf("+inject_bug: item #%0d goes to the CPU as 0x%08h instead of 0x%08h",
                                         it.item_no, word, it.encode()))
        end
        `uvm_info("FETCH", $sformatf("CPU fetched %s", it.convert2string()), UVM_MEDIUM)
        show_item(it, word);
        fetched_ap.write(it);
        seq_item_port.item_done();
      end else begin
        if (cfg.mode == MODE_INSTR_STREAM && addr > next_prog_addr && !prog_done)
          `uvm_error("FETCH", $sformatf("CPU fetched 0x%08h, past the next program address 0x%08h", addr, next_prog_addr))
        // already loaded (a refetch, or the firmware image); past the program: EBREAK
        word = (cfg.mode == MODE_INSTR_STREAM && addr >= next_prog_addr) ? EBREAK_WORD : mem.read(addr);
        `uvm_info("FETCH", $sformatf("CPU fetched 0x%08h from 0x%08h", word, addr), UVM_HIGH)
      end
    endtask

    // The program comes from firmware/: no sequence decides what the CPU does, but each bus access
    // still takes an item from the sequencer (bus_access_seq), filled in here before the driver
    // answers. So the waveform shows every access as a UVM transaction on axi_if.
    task automatic begin_access(rv_op_e kind, bit [31:0] addr, bit [31:0] data);
      if (cfg.mode != MODE_FIRMWARE) return;
      seq_item_port.get_next_item(req);
      items_fed++;
      req.op = kind; req.addr = addr; req.data = data; req.item_no = items_fed;
    endtask

    function void end_access();
      if (cfg.mode == MODE_FIRMWARE) seq_item_port.item_done();
    endfunction

    // Every task below starts just after a rising edge. What it reads from drv_cb are the CPU's
    // outputs 1 ps before that edge; what it writes reaches the CPU `GATE_IN_DELAY_PS after it.
    task automatic do_read();
      bit [31:0] addr = vif.drv_cb.araddr;
      bit        insn = vif.drv_cb.arprot[2];
      bit [31:0] word;
      begin_access(insn ? BUS_FETCH : BUS_LOAD, addr, mem.read(addr));
      wait_cycles(latency());
      vif.drv_cb.arready <= 1;       // AR handshake at the next posedge
      @(vif.drv_cb);
      vif.drv_cb.arready <= 0;
      if (insn) fetch_word(addr, word);
      else begin
        if (addr >= MEM_BYTES) `uvm_error("AXI", $sformatf("read outside memory: 0x%08h", addr))
        word = mem.read(addr);
      end
      wait_cycles(latency());
      vif.drv_cb.rdata  <= word;
      vif.drv_cb.rvalid <= 1;        // R handshake at the next posedge with rready
      do @(vif.drv_cb); while (vif.drv_cb.rready !== 1);
      vif.drv_cb.rvalid <= 0;
      end_access();
    endtask

    task automatic do_write();
      bit [31:0] addr = vif.drv_cb.awaddr;
      bit [31:0] data = vif.drv_cb.wdata;
      bit [3:0]  strb = vif.drv_cb.wstrb;
      begin_access(BUS_STORE, addr, data);
      wait_cycles(latency());
      vif.drv_cb.awready <= 1;       // AW and W handshakes at the next posedge
      vif.drv_cb.wready  <= 1;
      @(vif.drv_cb);
      vif.drv_cb.awready <= 0;
      vif.drv_cb.wready  <= 0;
      if (addr < MEM_BYTES) mem.write(addr, data, strb);
      else if (addr != CONSOLE_ADDR && addr != MAGIC_ADDR)
        `uvm_error("AXI", $sformatf("write outside memory: 0x%08h = 0x%08h", addr, data))
      wait_cycles(latency());
      vif.drv_cb.bvalid <= 1;        // B handshake at the next posedge with bready
      do @(vif.drv_cb); while (vif.drv_cb.bready !== 1);
      vif.drv_cb.bvalid <= 0;
      end_access();
    endtask

    task run_phase(uvm_phase phase);
      next_prog_addr = 0;
      vif.awready = 0; vif.wready = 0; vif.bvalid = 0;
      vif.arready = 0; vif.rvalid = 0; vif.rdata = 0;
      vif.dbg_item_no = 0; vif.dbg_instr = 0; vif.dbg_fetch_addr = 0; vif.dbg_instr_ascii = '0;
      forever begin
        @(vif.drv_cb);
        if (vif.resetn !== 1) continue;
        if (vif.drv_cb.arvalid === 1) do_read();
        else if (vif.drv_cb.awvalid === 1 && vif.drv_cb.wvalid === 1) do_write();
      end
    endtask
  endclass

  class axi_monitor extends uvm_monitor;
    `uvm_component_utils(axi_monitor)
    virtual axi_if vif;
    uvm_analysis_port #(axi_txn) ap;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      ap = new("ap", this);
      if (!uvm_config_db#(virtual axi_if)::get(this, "", "axi_vif", vif)) `uvm_fatal("NOVIF", "axi_vif not set")
    endfunction
    task run_phase(uvm_phase phase);
      bit [31:0] raddr, waddr, wdata;
      bit [3:0]  wstrb;
      bit        rinsn;
      // UVM code runs in the Reactive region, after the design's non-blocking updates: read the
      // signals through the clocking block, which gives their values just before the clock edge
      forever begin
        @(vif.mon_cb);
        if (!vif.resetn) continue;
        if (vif.mon_cb.arvalid && vif.mon_cb.arready) begin raddr = vif.mon_cb.araddr; rinsn = vif.mon_cb.arprot[2]; end
        if (vif.mon_cb.awvalid && vif.mon_cb.awready) waddr = vif.mon_cb.awaddr;
        if (vif.mon_cb.wvalid && vif.mon_cb.wready) begin wdata = vif.mon_cb.wdata; wstrb = vif.mon_cb.wstrb; end
        if (vif.mon_cb.rvalid && vif.mon_cb.rready) begin
          axi_txn t = axi_txn::type_id::create("rd");
          t.kind = rinsn ? AXI_FETCH : AXI_LOAD; t.addr = raddr; t.data = vif.mon_cb.rdata; t.strb = 0;
          ap.write(t);
        end
        if (vif.mon_cb.bvalid && vif.mon_cb.bready) begin
          axi_txn t = axi_txn::type_id::create("wr");
          t.kind = AXI_STORE; t.addr = waddr; t.data = wdata; t.strb = wstrb;
          `uvm_info("AXI-MON", t.convert2string(), UVM_HIGH)
          ap.write(t);
        end
      end
    endtask
  endclass

  class axi_slave_agent extends uvm_agent;
    `uvm_component_utils(axi_slave_agent)
    rv_sequencer     sqr;
    axi_slave_driver drv;
    axi_monitor      mon;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      sqr = rv_sequencer::type_id::create("sqr", this);
      drv = axi_slave_driver::type_id::create("drv", this);
      mon = axi_monitor::type_id::create("mon", this);
    endfunction
    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // IRQ agent
  // ---------------------------------------------------------------------------------------------
  class irq_driver extends uvm_driver #(irq_item);
    `uvm_component_utils(irq_driver)
    virtual irq_if vif;
    int pulses;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      if (!uvm_config_db#(virtual irq_if)::get(this, "", "irq_vif", vif)) `uvm_fatal("NOVIF", "irq_vif not set")
    endfunction
    task run_phase(uvm_phase phase);
      bit [31:0] lines;
      vif.irq = 0;
      forever begin
        seq_item_port.get_next_item(req);
        repeat (req.delay_cycles) @(vif.drv_cb);
        `uvm_info("IRQ", $sformatf("raising %s", req.convert2string()), UVM_MEDIUM)
        lines = 0; lines[req.line] = 1; vif.drv_cb.irq <= lines;
        repeat (req.pulse_cycles) @(vif.drv_cb);
        vif.drv_cb.irq <= 0;
        @(vif.drv_cb);
        pulses++;
        seq_item_port.item_done();
      end
    endtask
  endclass

  // counts the interrupts the CPU actually entered: eoi goes non-zero when the handler starts
  class irq_monitor extends uvm_monitor;
    `uvm_component_utils(irq_monitor)
    virtual irq_if vif;
    int served;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      if (!uvm_config_db#(virtual irq_if)::get(this, "", "irq_vif", vif)) `uvm_fatal("NOVIF", "irq_vif not set")
    endfunction
    task run_phase(uvm_phase phase);
      bit [31:0] prev = 0;
      forever begin
        @(vif.mon_cb);
        if (vif.mon_cb.eoi != 0 && prev == 0) begin
          served++;
          `uvm_info("IRQ", $sformatf("CPU entered its IRQ handler, eoi=0x%08h", vif.mon_cb.eoi), UVM_MEDIUM)
        end
        prev = vif.mon_cb.eoi;
      end
    endtask
  endclass

  class irq_agent extends uvm_agent;
    `uvm_component_utils(irq_agent)
    uvm_sequencer #(irq_item) sqr;
    irq_driver  drv;
    irq_monitor mon;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      sqr = uvm_sequencer#(irq_item)::type_id::create("sqr", this);
      drv = irq_driver::type_id::create("drv", this);
      mon = irq_monitor::type_id::create("mon", this);
    endfunction
    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Trace monitor
  // ---------------------------------------------------------------------------------------------
  class trace_monitor extends uvm_monitor;
    `uvm_component_utils(trace_monitor)
    virtual trace_if vif;
    uvm_analysis_port #(trace_txn) ap;
    bit trapped;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      ap = new("ap", this);
      if (!uvm_config_db#(virtual trace_if)::get(this, "", "trace_vif", vif)) `uvm_fatal("NOVIF", "trace_vif not set")
    endfunction
    task run_phase(uvm_phase phase);
      forever begin
        @(vif.mon_cb);
        if (!vif.resetn) continue;
        if (vif.mon_cb.trace_valid) begin
          trace_txn t = trace_txn::type_id::create("tr");
          t.flags = vif.mon_cb.trace_data[35:32];
          t.value = vif.mon_cb.trace_data[31:0];
          ap.write(t);
        end
        if (vif.mon_cb.trap && !trapped) begin
          trapped = 1;
          `uvm_info("TRAP", "the CPU trapped (EBREAK with IRQs masked, or a fault)", UVM_LOW)
        end
      end
    endtask
  endclass

  // ---------------------------------------------------------------------------------------------
  // Timing monitor: does the netlist meet the clock, as seen from outside and inside?
  //   outside: how long after the clock edge each group of outputs last changed (timing_if)
  //   inside:  the timing checks of the flip-flop and block RAM models (timing_if.timing_violations)
  // Without the cells' delays every output settles after 0 ps, and check_phase says so.
  // ---------------------------------------------------------------------------------------------
  class timing_monitor extends uvm_monitor;
    `uvm_component_utils(timing_monitor)
    virtual timing_if vif;
    pico_cfg cfg;
    int     cycles, late_cycles, period, seen_violations;
    int     worst[4];          // ps, per group
    longint worst_at[4];
    string  group[4];
    function new(string name, uvm_component parent);
      super.new(name, parent);
      group[0] = "AXI valid/ready"; group[1] = "AXI address"; group[2] = "AXI write data"; group[3] = "trace, trap, eoi";
    endfunction
    function void build_phase(uvm_phase phase);
      if (!uvm_config_db#(virtual timing_if)::get(this, "", "timing_vif", vif)) `uvm_fatal("NOVIF", "timing_vif not set")
      if (!uvm_config_db#(pico_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "cfg not set")
    endfunction
    function void sample(int g, int settle);
      if (settle > worst[g]) begin worst[g] = settle; worst_at[g] = $time; end
      if (settle + cfg.output_setup_ps > period) late_cycles++;
    endfunction
    task run_phase(uvm_phase phase);
      while (vif.resetn !== 1) @(vif.mon_cb);
      @(vif.mon_cb);                       // the cycle in which reset was released
      seen_violations = vif.timing_violations;
      if (seen_violations != 0) `uvm_error("TIMING", $sformatf("%0d timing violations before or at the release of reset", seen_violations))
      forever begin
        @(vif.mon_cb);
        cycles++;
        period = vif.period_ps;
        sample(0, vif.settle_ctl);
        sample(1, vif.settle_addr);
        sample(2, vif.settle_data);
        sample(3, vif.settle_trace);
        if (vif.timing_violations != seen_violations) begin
          // the first one says where to look in the waveform; check_phase gives the total
          if (seen_violations == 0) `uvm_warning("TIMING", "first timing violation inside the netlist, at this clock edge")
          seen_violations = vif.timing_violations;
        end
      end
    endtask
    function int worst_settle();
      int w = 0;
      for (int g = 0; g < 4; g++) if (worst[g] > w) w = worst[g];
      return w;
    endfunction
    function void check_phase(uvm_phase phase);
      if (cycles == 0) return;
      if (worst_settle() == 0)
        `uvm_error("TIMING", "the outputs change at the clock edge itself: the cell delays are off (TIMING not defined, or no gate-level add-on)")
      if (late_cycles != 0)
        `uvm_error("TIMING", $sformatf("outputs settled less than %0d ps before the clock edge %0d times", cfg.output_setup_ps, late_cycles))
      if (vif.timing_violations != 0)
        `uvm_error("TIMING", $sformatf("%0d timing violations at flip-flops and block RAMs of the netlist", vif.timing_violations))
    endfunction
    function void report_phase(uvm_phase phase);
      for (int g = 0; g < 4; g++)
        `uvm_info("TIMING", $sformatf("%-17s settle at most %5d ps after the clock edge (slack %5d ps), first in the cycle ending at %0d ps",
                                      group[g], worst[g], period - cfg.output_setup_ps - worst[g], worst_at[g]), UVM_NONE)
      `uvm_info("TIMING", $sformatf("clock period %0d ps, %0d cycles, timing violations=%0d, late outputs=%0d",
                                    period, cycles, vif.timing_violations, late_cycles), UVM_NONE)
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Reference model: a tiny RV32I instruction-set simulator for the items above
  // ---------------------------------------------------------------------------------------------
  class rv32_ref_model extends uvm_object;
    `uvm_object_utils(rv32_ref_model)
    bit [31:0] x[32];
    bit [31:0] dmem[int];
    function new(string name = "rv32_ref_model"); super.new(name); endfunction

    // what step() predicts for the item it just executed:
    trace_txn  pred[$];       // the trace records, in order (ALU: write-back; LW / SW: address, then value)
    bit        has_store;     // the AXI write it must make
    bit [31:0] st_addr, st_data;

    // Executes one item and fills pred / has_store / st_addr / st_data.
    function void step(rv_instr_item it);
      bit [31:0] a = x[it.rs1], b = x[it.rs2], im = it.imm, r = 0;
      bit [31:0] sx = {{20{im[11]}}, im[11:0]};   // the CPU sign-extends the 12-bit immediate
      bit        wb = 1;
      pred.delete();
      has_store = 0;
      case (it.op)
        OP_ADD:   r = a + b;
        OP_SUB:   r = a - b;
        OP_SLL:   r = a << b[4:0];
        OP_SLT:   r = ($signed(a) < $signed(b)) ? 1 : 0;
        OP_SLTU:  r = (a < b) ? 1 : 0;
        OP_XOR:   r = a ^ b;
        OP_SRL:   r = a >> b[4:0];
        OP_SRA:   r = $signed(a) >>> b[4:0];
        OP_OR:    r = a | b;
        OP_AND:   r = a & b;
        OP_ADDI:  r = a + sx;
        OP_SLTI:  r = ($signed(a) < $signed(sx)) ? 1 : 0;
        OP_SLTIU: r = (a < sx) ? 1 : 0;
        OP_XORI:  r = a ^ sx;
        OP_ORI:   r = a | sx;
        OP_ANDI:  r = a & sx;
        OP_SLLI:  r = a << im[4:0];
        OP_SRLI:  r = a >> im[4:0];
        OP_SRAI:  r = $signed(a) >>> im[4:0];
        OP_LUI:   r = {im[19:0], 12'h000};
        OP_LW: begin
          bit [31:0] ad = a + sx;
          r = dmem.exists(ad >> 2) ? dmem[ad >> 2] : 0;
          push(4'b0010, ad);
        end
        OP_SW: begin
          bit [31:0] ad = a + sx;
          wb = 0;
          has_store = 1; st_addr = ad; st_data = b;
          if (ad < MEM_BYTES) dmem[ad >> 2] = b;
          push(4'b0010, ad);
          push(4'b0000, b);
        end
        OP_EBREAK: wb = 0;
      endcase
      if (wb) begin
        push(4'b0000, r);
        if (it.rd != 0) x[it.rd] = r;
      end
    endfunction

    function void push(bit [3:0] f, bit [31:0] v);
      trace_txn t = new("exp");
      t.flags = f; t.value = v;
      pred.push_back(t);
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Scoreboard
  // ---------------------------------------------------------------------------------------------
  class pico_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(pico_scoreboard)
    uvm_tlm_analysis_fifo #(rv_instr_item) fetched_fifo;
    uvm_tlm_analysis_fifo #(trace_txn)     trace_fifo;
    uvm_tlm_analysis_fifo #(axi_txn)       axi_fifo;
    pico_cfg       cfg;
    rv32_ref_model iss;

    trace_txn      exp_trace[$];
    string         exp_owner[$];    // which item each expected trace record belongs to
    bit [31:0]     exp_st_addr[$], exp_st_data[$];
    string         exp_st_owner[$];
    int n_match, n_mismatch, n_store_ok, n_store_bad, n_items;
    string console_line;
    string console_text;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
      fetched_fifo = new("fetched_fifo", this);
      trace_fifo   = new("trace_fifo", this);
      axi_fifo     = new("axi_fifo", this);
      iss = rv32_ref_model::type_id::create("iss");
      if (!uvm_config_db#(pico_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "cfg not set")
    endfunction

    task run_phase(uvm_phase phase);
      fork
        predict_loop();
        trace_loop();
        axi_loop();
      join_none
    endtask

    // every fetched item goes through the ISS, which predicts its trace records and store
    task predict_loop();
      rv_instr_item it;
      forever begin
        fetched_fifo.get(it);
        n_items++;
        iss.step(it);
        foreach (iss.pred[k]) begin
          exp_trace.push_back(iss.pred[k]);
          exp_owner.push_back(it.convert2string());
        end
        if (iss.has_store) begin
          exp_st_addr.push_back(iss.st_addr); exp_st_data.push_back(iss.st_data); exp_st_owner.push_back(it.disasm());
        end
      end
    endtask

    task trace_loop();
      trace_txn t;
      forever begin
        trace_fifo.get(t);
        if (cfg.mode != MODE_INSTR_STREAM) continue;
        if (exp_trace.size() == 0) begin
          `uvm_info("SB", $sformatf("trace record with no prediction (after the program): %s", t.convert2string()), UVM_HIGH)
          continue;
        end
        begin
          trace_txn e = exp_trace.pop_front();
          string owner = exp_owner.pop_front();
          if (e.flags == t.flags && e.value == t.value) begin
            n_match++;
            `uvm_info("SB", $sformatf("%-42s trace %s  MATCH", owner, t.convert2string()), UVM_MEDIUM)
          end else begin
            n_mismatch++;
            `uvm_error("SB", $sformatf("%-42s trace %s, reference model expected %s  MISMATCH",
                                       owner, t.convert2string(), e.convert2string()))
          end
        end
      end
    endtask

    task axi_loop();
      axi_txn t;
      forever begin
        axi_fifo.get(t);
        if (t.kind != AXI_STORE) continue;
        // console and pass magic
        if (t.addr == CONSOLE_ADDR) begin
          byte c = t.data[7:0];
          if (c == 8'h0a) begin
            `uvm_info("CONSOLE", console_line, UVM_LOW)
            console_text = {console_text, console_line, "\n"};
            console_line = "";
            cfg.console_lines++;
          end else console_line = {console_line, string'(c)};
        end
        if (t.addr == MAGIC_ADDR && t.data == MAGIC_VALUE) begin
          cfg.passed_magic = 1;
          `uvm_info("SB", "the CPU stored the pass magic 123456789 to 0x20000000", UVM_LOW)
        end
        // every store the program makes must match the reference model
        if (cfg.mode == MODE_INSTR_STREAM) begin
          if (exp_st_addr.size() == 0)
            `uvm_error("SB", $sformatf("unexpected store %s", t.convert2string()))
          else begin
            bit [31:0] ea = exp_st_addr.pop_front(), ed = exp_st_data.pop_front();
            string who = exp_st_owner.pop_front();
            if (ea == t.addr && ed == t.data && t.strb == 4'hf) begin
              n_store_ok++;
              `uvm_info("SB", $sformatf("%-22s AXI write 0x%08h -> [0x%08h]  MATCH", who, t.data, t.addr), UVM_MEDIUM)
            end else begin
              n_store_bad++;
              `uvm_error("SB", $sformatf("%-22s AXI write 0x%08h -> [0x%08h] strb=%04b, expected 0x%08h -> [0x%08h]  MISMATCH",
                                         who, t.data, t.addr, t.strb, ed, ea))
            end
          end
        end
      end
    endtask

    function void report_phase(uvm_phase phase);
      if (console_line.len() > 0) `uvm_info("CONSOLE", console_line, UVM_LOW)
      if (cfg.mode == MODE_INSTR_STREAM) begin
        `uvm_info("SB", $sformatf("items=%0d  trace match=%0d mismatch=%0d  stores ok=%0d bad=%0d  unchecked predictions=%0d",
                                  n_items, n_match, n_mismatch, n_store_ok, n_store_bad, exp_trace.size()), UVM_NONE)
        if (exp_trace.size() != 0 || exp_st_addr.size() != 0)
          `uvm_error("SB", $sformatf("%0d trace records and %0d stores were predicted but never seen",
                                     exp_trace.size(), exp_st_addr.size()))
      end
      if (!cfg.passed_magic) `uvm_error("SB", "the CPU never stored the pass magic to 0x20000000")
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Environment
  // ---------------------------------------------------------------------------------------------
  class pico_env extends uvm_env;
    `uvm_component_utils(pico_env)
    axi_slave_agent axi;
    irq_agent       irq;
    trace_monitor   trc;
    timing_monitor  tim;
    pico_scoreboard sb;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      axi = axi_slave_agent::type_id::create("axi", this);
      irq = irq_agent::type_id::create("irq", this);
      trc = trace_monitor::type_id::create("trc", this);
      tim = timing_monitor::type_id::create("tim", this);
      sb  = pico_scoreboard::type_id::create("sb", this);
    endfunction
    function void connect_phase(uvm_phase phase);
      axi.drv.fetched_ap.connect(sb.fetched_fifo.analysis_export);
      axi.mon.ap.connect(sb.axi_fifo.analysis_export);
      trc.ap.connect(sb.trace_fifo.analysis_export);
    endfunction
  endclass

  // ---------------------------------------------------------------------------------------------
  // Sequences
  // ---------------------------------------------------------------------------------------------
  class rv_base_seq extends uvm_sequence #(rv_instr_item);
    `uvm_object_utils(rv_base_seq)
    function new(string name = "rv_base_seq"); super.new(name); endfunction
    // send one directed instruction; returns when the CPU has fetched it
    task send(rv_op_e op, int rd = 0, int rs1 = 0, int rs2 = 0, int imm = 0);
      rv_instr_item it = rv_instr_item::make(op, rd, rs1, rs2, imm);
      start_item(it);
      finish_item(it);
    endtask
    // print one character: ADDI x1,x0,c ; SW x1,0(x30)
    task putc(byte c);
      send(OP_ADDI, 1, 0, 0, c);
      send(OP_SW, 0, R_CONSOLE, 1, 0);
    endtask
  endclass

  // Clear x1..x28 and set the base registers every later sequence relies on.
  // picorv32 does not reset its register file (REGS_INIT_ZERO = 0): a register nobody wrote
  // holds X. firmware/start.S zeroes every register first for the same reason.
  class init_seq extends rv_base_seq;
    `uvm_object_utils(init_seq)
    function new(string name = "init_seq"); super.new(name); endfunction
    task body();
      for (int r = 1; r <= R_LAST; r++) send(OP_ADDI, r, 0, 0, 0);   // xr = 0
      send(OP_LUI, R_CONSOLE, 0, 0, CONSOLE_ADDR >> 12);   // x30 = 0x10000000
      send(OP_LUI, R_MAGIC,   0, 0, MAGIC_ADDR >> 12);     // x29 = 0x20000000
      send(OP_LUI, R_DATA,    0, 0, DATA_BASE >> 12);      // x31 = 0x00008000
    endtask
  endclass

  // a short directed program you can follow cycle by cycle
  class demo_seq extends rv_base_seq;
    `uvm_object_utils(demo_seq)
    function new(string name = "demo_seq"); super.new(name); endfunction
    task body();
      putc("H"); putc("I"); putc(8'h0a);               // console: "HI"
      send(OP_ADDI, 1, 0, 0, 5);                       // x1 = 5
      send(OP_ADDI, 2, 0, 0, 7);                       // x2 = 7
      send(OP_ADD,  3, 1, 2);                          // x3 = x1 + x2 = 12
      send(OP_SW,   0, R_DATA, 3, 0);                  // mem[0x8000] = 12
      send(OP_LW,   4, R_DATA, 0, 0);                  // x4 = mem[0x8000] = 12
      send(OP_SUB,  5, 4, 1);                          // x5 = 12 - 5 = 7
      send(OP_SLLI, 6, 5, 0, 4);                       // x6 = 7 << 4 = 112
      send(OP_SW,   0, R_DATA, 6, 4);                  // mem[0x8004] = 112
    endtask
  endclass

  // random RV32I code, then every register stored so all results are visible on the bus
  class rand_alu_seq extends rv_base_seq;
    `uvm_object_utils(rand_alu_seq)
    int unsigned n = 10;
    function new(string name = "rand_alu_seq"); super.new(name); endfunction
    task body();
      repeat (n) begin
        rv_instr_item it = rv_instr_item::type_id::create("rnd");
        start_item(it);
        if (!it.randomize()) `uvm_error("RAND", "rv_instr_item randomize failed")
        finish_item(it);
      end
      for (int r = 1; r <= R_LAST; r++) send(OP_SW, 0, R_DATA, r, 128 + 4 * (r % 32));
    endtask
  endclass

  // store the pass magic, then stop the CPU
  class end_seq extends rv_base_seq;
    `uvm_object_utils(end_seq)
    function new(string name = "end_seq"); super.new(name); endfunction
    task body();
      // x1 = 123456789 = 0x075BCD15. ADDI sign-extends its 12-bit immediate (0xD15 -> -747),
      // so LUI loads 0x075BD000 and ADDI adds -747.
      bit [31:0] lo = {{20{MAGIC_VALUE[11]}}, MAGIC_VALUE[11:0]};
      bit [31:0] hi = (MAGIC_VALUE - lo) >> 12;
      send(OP_LUI,  1, 0, 0, hi);
      send(OP_ADDI, 1, 1, 0, int'(lo));
      send(OP_SW,   0, R_MAGIC, 1, 0);
      send(OP_EBREAK);
    endtask
  endclass

  // one blank item for each bus access of a firmware program; the driver fills it in
  class bus_access_seq extends rv_base_seq;
    `uvm_object_utils(bus_access_seq)
    function new(string name = "bus_access_seq"); super.new(name); endfunction
    task body();
      forever begin
        rv_instr_item it = rv_instr_item::type_id::create("bus");
        start_item(it);
        finish_item(it);
      end
    endtask
  endclass

  class irq_pulse_seq extends uvm_sequence #(irq_item);
    `uvm_object_utils(irq_pulse_seq)
    int unsigned n = 3;
    function new(string name = "irq_pulse_seq"); super.new(name); endfunction
    task body();
      repeat (n) begin
        irq_item it = irq_item::type_id::create("irq");
        start_item(it);
        if (!it.randomize()) `uvm_error("RAND", "irq_item randomize failed")
        finish_item(it);
      end
    endtask
  endclass

  // ---------------------------------------------------------------------------------------------
  // Tests
  // ---------------------------------------------------------------------------------------------
  class pico_base_test extends uvm_test;
    `uvm_component_utils(pico_base_test)
    pico_env       env;
    pico_cfg       cfg;
    pico_mem_model mem;
    virtual trace_if tvif;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    virtual function void configure();
    endfunction

    function void build_phase(uvm_phase phase);
      int v;
      cfg = pico_cfg::type_id::create("cfg");
      mem = pico_mem_model::type_id::create("mem");
      configure();
      // plusargs override the test's defaults
      if ($value$plusargs("min_latency=%d", v)) cfg.min_latency = v;
      if ($value$plusargs("max_latency=%d", v)) cfg.max_latency = v;
      if ($value$plusargs("max_cycles=%d", v))  cfg.max_cycles = v;
      if ($value$plusargs("output_setup_ps=%d", v)) cfg.output_setup_ps = v;
      if ($value$plusargs("inject_bug=%d", v))  cfg.inject_bug_item = v;
      else if ($test$plusargs("inject_bug"))    cfg.inject_bug_item = -1;  // the first ADD
      if (cfg.max_latency < cfg.min_latency) cfg.max_latency = cfg.min_latency;
      uvm_config_db#(pico_cfg)::set(this, "*", "cfg", cfg);
      uvm_config_db#(pico_mem_model)::set(this, "*", "mem", mem);
      if (!uvm_config_db#(virtual trace_if)::get(this, "", "trace_vif", tvif)) `uvm_fatal("NOVIF", "trace_vif not set")
      env = pico_env::type_id::create("env", this);
    endfunction

    // wait until the CPU traps, or give up after cfg.max_cycles
    task wait_for_trap();
      int c = 0;
      while (tvif.resetn !== 1) @(tvif.mon_cb);   // trap is X until the CPU leaves reset
      while (tvif.mon_cb.trap !== 1 && c < cfg.max_cycles) begin
        @(tvif.mon_cb);
        c++;
      end
      if (tvif.mon_cb.trap !== 1) `uvm_error("TIMEOUT", $sformatf("no trap after %0d cycles", cfg.max_cycles))
      repeat (10) @(tvif.mon_cb);   // let the last trace records and stores drain
    endtask
  endclass

  // UVM writes the program: every item is an instruction the CPU fetches
  class gate_instr_stream_test extends pico_base_test;
    `uvm_component_utils(gate_instr_stream_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function void configure();
      cfg.mode = MODE_INSTR_STREAM;
      cfg.min_latency = 0;
      cfg.max_latency = 2;
      cfg.max_cycles  = 3000;     // the program needs about 800 clock cycles
    endfunction
    task run_phase(uvm_phase phase);
      init_seq     s_init = init_seq::type_id::create("s_init");
      demo_seq     s_demo = demo_seq::type_id::create("s_demo");
      rand_alu_seq s_rand = rand_alu_seq::type_id::create("s_rand");
      end_seq      s_end  = end_seq::type_id::create("s_end");
      int v;
      if ($value$plusargs("n_rand=%d", v)) s_rand.n = v;
      phase.raise_objection(this);
      `uvm_info("TEST", $sformatf("gate_instr_stream_test: init + demo + %0d random instructions + end, AXI latency %0d..%0d",
                                  s_rand.n, cfg.min_latency, cfg.max_latency), UVM_LOW)
      s_init.start(env.axi.sqr);
      s_demo.start(env.axi.sqr);
      s_rand.start(env.axi.sqr);
      s_end.start(env.axi.sqr);
      wait_for_trap();
      phase.drop_objection(this);
    endtask
  endclass

  // firmware/hello.hex runs: it prints "hello world", checks a sum and stores the pass magic
  class gate_hello_test extends pico_base_test;
    `uvm_component_utils(gate_hello_test)
    string expected;      // what the program must print
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function void configure();
      cfg.mode = MODE_FIRMWARE;
      cfg.firmware_file = "firmware/hello.hex";
      cfg.max_latency = 0;
      cfg.max_cycles  = 2000;
      expected = "hello world\n";
    endfunction
    // the memory image, and the items for the CPU's accesses to it
    task start_firmware();
      bus_access_seq s_bus = bus_access_seq::type_id::create("s_bus");
      load();
      fork
        s_bus.start(env.axi.sqr);
      join_none
    endtask
    function void load();
      string f;
      int n;
      if ($value$plusargs("firmware=%s", f)) cfg.firmware_file = f;
      n = mem.load_hex(cfg.firmware_file);
      if (n <= 0) `uvm_fatal("FW", $sformatf("cannot read %s", cfg.firmware_file))
      `uvm_info("TEST", $sformatf("%s: %s, AXI latency %0d..%0d", get_type_name(), cfg.firmware_file,
                                  cfg.min_latency, cfg.max_latency), UVM_LOW)
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      start_firmware();
      wait_for_trap();
      phase.drop_objection(this);
    endtask
    function void check_phase(uvm_phase phase);
      if ({env.sb.console_text, env.sb.console_line} != expected)
        `uvm_error("CONSOLE", "the program did not print the expected text")
    endfunction
  endclass

  // firmware/irq.hex runs: its handler prints one '!' per interrupt, and it ends after three.
  // UVM pulses irq[4] or irq[5] at random times and compares the counts.
  class gate_irq_test extends gate_hello_test;
    `uvm_component_utils(gate_irq_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function void configure();
      super.configure();
      cfg.firmware_file = "firmware/irq.hex";
      cfg.max_latency = 1;
      expected = "irq!!!\n";
    endfunction
    task run_phase(uvm_phase phase);
      irq_pulse_seq s_irq = irq_pulse_seq::type_id::create("s_irq");
      phase.raise_objection(this);
      start_firmware();
      fork
        s_irq.start(env.irq.sqr);
      join_none
      wait_for_trap();
      `uvm_info("TEST", $sformatf("IRQ pulses sent=%0d, IRQ handler entries=%0d", env.irq.drv.pulses, env.irq.mon.served), UVM_NONE)
      if (env.irq.mon.served != s_irq.n)
        `uvm_error("IRQ", $sformatf("the CPU entered its IRQ handler %0d times, expected %0d", env.irq.mon.served, s_irq.n))
      phase.drop_objection(this);
    endtask
  endclass

endpackage
