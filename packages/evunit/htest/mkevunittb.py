"""Evunit behavioral testbench: masked IRQ gating and hardware barrier threshold."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
nc = int(k.get("cores", 4))
hb = bool(k.get("hwBarrier", True))

(out / f"Evunit{label}Tb.bsv").write_text(f'''package Evunit{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Evunit::*;

(* synthesize *)
module mkEvunit{label}Tb(Empty);
  EvunitIfc#(8, 32, {nc}) dut <- mkEvunit(EvunitCfg {{ hwBarrier: {str(hb).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkConfigReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);
  Reg#(Bit#(16)) wdCyc <- mkConfigReg(0);

  rule watchdog;
    wdCyc <= wdCyc + 1;
    if (wdCyc > 500) begin $display("FAIL TIMEOUT EvunitTb"); $finish(1); end
  endrule

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h3, wstrb: 4'hF }});
      end
      2: begin
        // Trigger event 0x05 while mask is 0 -> irq MUST remain 0
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h05, wstrb: 4'hF }});
      end
      4: begin
        let st <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        if (irqObs || st.rdata[0] != 1'b0) begin $display("FAIL unmasked irq st=%08h irq=%b", st.rdata, irqObs); failNow = True; end
      end
      5: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h01, wstrb: 4'hF }}); // unmask bit 0
      end
      7: begin
        let st <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || st.rdata[0] != 1'b1) begin $display("FAIL masked irq st=%08h", st.rdata); failNow = True; end
      end
      8: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h10, write: True, wdata: 32'd2, wstrb: 4'hF }}); // barrier threshold=2
      end
      9: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 32'h1, wstrb: 4'hF }}); // 1 core arrives
      end
      11: begin
        let st <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        if (st.rdata[1] != 1'b0) begin $display("FAIL early barrier st=%08h", st.rdata); failNow = True; end
      end
      12: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 32'h2, wstrb: 4'hF }}); // 2nd core arrives
      end
      14: begin
        if ({str(hb).title()}) begin
          let st <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
          if (st.rdata[1] != 1'b1) begin $display("FAIL barrier rel st=%08h", st.rdata); failNow = True; end
        end
      end
      default: if (step >= 16) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS EvunitTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8", newline="\n")
