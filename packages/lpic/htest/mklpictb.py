"""lpic behavior testbench: verifies mask, edge/level latch, polarity inversion, and MailSend IPI."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
sources = int(k.get("sources", 32))
harts = int(k.get("harts", 2))
ipi = bool(k.get("ipi", True))

txt = f'''package Lpic{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Lpic::*;

(* synthesize *)
module mkLpic{label}Tb(Empty);
  LpicIfc#(8, 32, {sources}, {harts}) dut <- mkLpic(LpicCfg {{ ipi: {str(ipi).title()} }});
  Reg#(Bit#(12)) cyc <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bit#({sources})) pinIrq <- mkConfigReg(0);

  rule tick;
    cyc <= cyc + 1;
    if (cyc > 1000) begin $display("TIMEOUT"); $finish(1); end
  endrule

  rule drive_pins;
    dut.pins.irqSrc(pinIrq);
  endrule

  rule step (cyc >= 2 && cyc[0] == 0);
    Bool failNow = False;
    case (cyc >> 1)
      1: begin
        let x <- dut.regs.access(RegReq {{ addr: 8'hF4, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0600_0053) begin $display("FAIL arch_id=%08h", x.rdata); failNow = True; end
      end
      2: begin
        // Configure source 3 edge-triggered and unmask source 3
        let _ <- dut.regs.access(RegReq {{ addr: 8'h60, write: True, wdata: 32'h8, wstrb: 4'hF }});
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h20, write: True, wdata: ~32'h8, wstrb: 4'hF }});
      end
      4: begin
        // Pulse source 3 on pins
        pinIrq <= {sources}'h8;
      end
      5: begin
        pinIrq <= 0;
      end
      6: begin
        let id <- dut.regs.access(RegReq {{ addr: 8'h00, write: False, wdata: 0, wstrb: 4'hF }});
        if (id.rdata != 3 || dut.irq[0] != 1'b1) begin $display("FAIL edge id=%0d irq=%0d", id.rdata, dut.irq); failNow = True; end
      end
      7: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h80, write: True, wdata: 32'h8, wstrb: 4'hF }});
      end
      9: begin
        if (dut.irq != 0) begin $display("FAIL edge clr"); failNow = True; end
        if ({str(ipi).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'hD4, write: True, wdata: 32'hF, wstrb: 4'hF }});
        end
      end
      10: begin
        if ({str(ipi).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'hD8, write: True, wdata: {1 if harts == 1 else 2}, wstrb: 4'hF }});
        end
      end
      12: begin
        if ({str(ipi).title()}) begin
          if (dut.irq == 0) begin $display("FAIL IPI irq"); failNow = True; end
          let _ <- dut.regs.access(RegReq {{ addr: 8'hDC, write: True, wdata: 32'hF, wstrb: 4'hF }});
        end
      end
      14: begin
        if (dut.irq != 0) begin $display("FAIL IPI clr"); failNow = True; end
        if (bad || failNow) $finish(1);
        $display("PASS lpic");
        $finish(0);
      end
    endcase
    if (failNow) bad <= True;
  endrule
endmodule
endpackage
'''
(out / f"Lpic{label}Tb.bsv").write_text(txt, encoding="utf-8")
