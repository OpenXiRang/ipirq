"""plic behavior testbench generator."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs", {})
nsrc = int(k.get("sources", 32))
nctx = int(k.get("contexts", 2))
irq_set = bool(k.get("irqSet", False))
edge_trig = bool(k.get("edgeTrig", False))

cap_val = nsrc | (nctx << 8) | ((1 if irq_set else 0) << 16) | ((1 if edge_trig else 0) << 17)

NL = chr(10)
lo = 0
hi = min(nsrc - 1, 5)
pair = nsrc >= 2
srcmask = (1 << lo) | (1 << hi) if pair else 1
mask = (srcmask << 1)
first = (hi + 1) if pair else 1
second = (lo + 1) if pair else 0
why1 = (f"source {hi}, the higher priority" if pair else "the only source there is")
why2 = ("the first one is in flight" if pair else "the only source is in flight, so nothing is left")
prio = NL.join([
    f"      0: wr(prioAt({lo}), 1);",
] + ([f"      1: wr(prioAt({hi}), 4);"] if pair else ["      1: noAction;"]))

after_thr = "TieSet" if pair else ("IrqSetTest" if irq_set else ("EdgeTrigTest" if edge_trig else "IdCheck"))
after_tie = "IrqSetTest" if irq_set else ("EdgeTrigTest" if edge_trig else "IdCheck")
after_irq_set = "EdgeTrigTest" if edge_trig else "IdCheck"

extra_phases = ""
if irq_set:
    extra_phases += "IrqSetTest, "
if edge_trig:
    extra_phases += "EdgeTrigTest, "
extra_phases += "IdCheck, "

irq_set_rules = (f'''
  Reg#(Bit#(8)) g5 <- mkReg(0);
  rule irqSetTest (ph == IrqSetTest);
    case (g5)
      0: wr(rCLAIM, {second});
      1: wr(rTHRESH, 0);
      2: wr(rEN0, 32'h2);
      3: wr(prioAt(0), 2);
      4: src <= 0;
      5: wr(24'h001080, 32'h2);
      8: begin
        let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 1) begin
          $display("FAIL irqSet claim gave %0d, want 1", x.rdata);
          bad <= True;
        end
      end
      9: wr(rCLAIM, 1);
      default: noAction;
    endcase
    if (g5 > 12) begin ph <= {after_irq_set}; g5 <= 0; end else g5 <= g5 + 1;
  endrule
''' if irq_set else "")

edge_trig_rules = (f'''
  Reg#(Bit#(8)) g6 <- mkReg(0);
  rule edgeTrigTest (ph == EdgeTrigTest);
    case (g6)
      0: wr(rCLAIM, {second});
      1: wr(rTHRESH, 0);
      2: wr(rEN0, 32'h2);
      3: wr(prioAt(0), 2);
      4: wr(24'h0010C0, 32'h2);
      5: src <= 0;
      7: src <= 1;
      9: src <= 0;
      12: begin
        let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 1) begin
          $display("FAIL edgeTrig latched claim gave %0d, want 1", x.rdata);
          bad <= True;
        end
      end
      13: wr(rCLAIM, 1);
      16: begin
        let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 0) begin
          $display("FAIL edgeTrig re-claim after complete gave %0d, want 0", x.rdata);
          bad <= True;
        end
      end
      default: noAction;
    endcase
    if (g6 > 18) begin ph <= IdCheck; g6 <= 0; end else g6 <= g6 + 1;
  endrule
''' if edge_trig else "")

txt = f'''package Plic{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Plic::*;

function Bit#(24) prioAt(Integer s) = fromInteger(4 + 4 * s);
Bit#(24) rEN0    = 24'h002000;
Bit#(24) rTHRESH = 24'h200000;
Bit#(24) rCLAIM  = 24'h200004;

typedef enum {{ Ids, IdsChk, IdsEnd,
               Cfg, Idle, Fire, Claim, Gap1, Recheck, Complete, Gap2,
               Reclaim, Free, ThrSet, ThrGap, ThrChk, TieSet, TieChk,
               {extra_phases}Done }}
  Phase deriving (Bits, Eq);

(* synthesize *)
module mkPlic{label}Tb(Empty);
  PlicIfc#(24, 32, {nsrc}, {nctx}) p <- mkPlic(PlicCfg {{
      irqSet: {"True" if irq_set else "False"},
      edgeTrig: {"True" if edge_trig else "False"} }});

  Reg#(Phase)    ph  <- mkReg(Ids);
  Reg#(Bit#(8))  s   <- mkReg(0);
  Reg#(Bit#(32)) cyc <- mkReg(0);
  Reg#(Bool)     bad <- mkReg(False);
  Reg#(Bit#({nsrc})) src <- mkReg(0);
  Reg#(Bool)     sawEip <- mkReg(False);
  Reg#(Bool)     eipNow <- mkConfigReg(False);
  Reg#(Bit#(8))  g3 <- mkReg(0);
  Reg#(Bit#(32)) pendSeen <- mkReg(0);
  Reg#(Bit#(8))  g4 <- mkReg(0);

  rule pins;
    p.pins.src(src);
    if (p.eip[0] == 1) sawEip <= True;
    eipNow <= p.eip[0] == 1;
  endrule

  rule timeout;
    cyc <= cyc + 1;
    if (cyc > 20000) begin
      $display("TIMEOUT in phase %0d", pack(ph));
      $finish(1);
    end
  endrule

  function Action wr(Bit#(24) a, Bit#(32) d) = action
    let _ <- p.regs.access(RegReq {{ addr: a, write: True, wdata: d, wstrb: 4'hF }});
  endaction;

  rule ids (ph == Ids);
    case (s)
      0: wr(prioAt(0), 7);
      1: wr(rEN0, 32'h00000002);
      2: wr(rTHRESH, 0);
      3: src <= 1;
      6: action
           let x <- p.regs.access(RegReq {{ addr: 24'h001000, write: False, wdata: 0, wstrb: 4'hF }});
           pendSeen <= x.rdata;
         endaction
      10: ph <= IdsChk;
      default: noAction;
    endcase
    if (s < 10) s <= s + 1; else s <= 0;
  endrule

  rule idsChk (ph == IdsChk);
    let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
    Bool wrong = False;
    if (x.rdata != 1) begin
      $display("FAIL enable bit 1 should enable interrupt id 1, claim gave %0d", x.rdata);
      wrong = True;
    end
    if (pendSeen[0] != 0) begin
      $display("FAIL pending bit 0 is not hardwired to zero: %08h", pendSeen);
      wrong = True;
    end
    if (pendSeen[1] != 1) begin
      $display("FAIL interrupt id 1 should be pending in bit 1: %08h", pendSeen);
      wrong = True;
    end
    if (wrong) bad <= True;
    ph <= IdsEnd;
  endrule

  rule idsEnd (ph == IdsEnd);
    case (s)
      0: wr(rCLAIM, 1);
      1: wr(rEN0, 0);
      2: src <= 0;
      5: ph <= Cfg;
      default: noAction;
    endcase
    if (s < 5) s <= s + 1; else s <= 0;
  endrule

  rule cfg (ph == Cfg);
    case (s)
{prio}
      2: wr(rEN0, 32'h{mask:08X});
      3: wr(rTHRESH, 0);
      default: ph <= Idle;
    endcase
    s <= s + 1;
  endrule

  rule idle (ph == Idle);
    src <= {nsrc}'h{srcmask:X};
    ph  <= Fire;
  endrule

  rule fire (ph == Fire);
    ph <= Claim;
  endrule

  rule claim (ph == Claim);
    let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
    if (x.rdata != {first}) begin
      $display("FAIL claim gave %0d, want {first} ({why1})", x.rdata);
      bad <= True;
    end
    ph <= Gap1;
  endrule

  rule gap1 (ph == Gap1);
    ph <= Recheck;
  endrule

  rule recheck (ph == Recheck);
    let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
    if (x.rdata != {second}) begin
      $display("FAIL second claim gave %0d, want {second} ({why2})", x.rdata);
      bad <= True;
    end
    ph <= Complete;
  endrule

  rule complete (ph == Complete);
    wr(rCLAIM, {first});
    ph <= Gap2;
  endrule

  Reg#(Bit#(8)) g2 <- mkReg(0);
  rule gap2 (ph == Gap2);
    if (g2 > 8) ph <= Reclaim; else g2 <= g2 + 1;
  endrule

  rule reclaim (ph == Reclaim);
    let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
    if (x.rdata != {first}) begin
      $display("FAIL after completing, claim gave %0d, want {first} again", x.rdata);
      bad <= True;
    end
    ph <= Free;
  endrule

  rule freeIt (ph == Free);
    wr(rCLAIM, {first});
    ph <= ThrSet;
  endrule

  rule thrSet (ph == ThrSet);
    wr(rTHRESH, 7);
    ph <= ThrGap;
  endrule

  rule thrGap (ph == ThrGap);
    if (g3 > 8) ph <= ThrChk; else g3 <= g3 + 1;
  endrule

  rule thrChk (ph == ThrChk);
    let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
    Bool wrong = False;
    if (x.rdata != {first}) begin
      $display("FAIL claim gave %0d under a full threshold, want {first}", x.rdata);
      wrong = True;
    end
    if (eipNow) begin
      $display("FAIL notification still asserted under a full threshold");
      wrong = True;
    end
    if (wrong) bad <= True;
    ph <= {after_thr};
  endrule

  rule tieSet (ph == TieSet);
    case (g4)
      0: wr(rCLAIM, {first});
      1: wr(rCLAIM, {second});
      2: wr(prioAt({hi}), 1);
      default: noAction;
    endcase
    if (g4 > 10) ph <= TieChk; else g4 <= g4 + 1;
  endrule

  rule tieChk (ph == TieChk);
    let x <- p.regs.access(RegReq {{ addr: rCLAIM, write: False, wdata: 0, wstrb: 4'hF }});
    if (x.rdata != {second}) begin
      $display("FAIL two sources share a priority and claim gave %0d, want the lower id {second}", x.rdata);
      bad <= True;
    end
    ph <= {after_tie};
  endrule
{irq_set_rules}{edge_trig_rules}
  Reg#(Bit#(4)) idStep <- mkReg(0);
  rule idCheck (ph == IdCheck);
    case (idStep)
      0: begin
        let x <- p.regs.access(RegReq {{ addr: 24'h3FFFF4, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0600_0011) begin $display("FAIL arch_id %08h", x.rdata); bad <= True; end
      end
      1: begin
        let x <- p.regs.access(RegReq {{ addr: 24'h3FFFF8, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h{cap_val:08X}) begin $display("FAIL cap %08h want {cap_val:08X}", x.rdata); bad <= True; end
      end
      2: begin
        let x <- p.regs.access(RegReq {{ addr: 24'h3FFFFC, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0001_0000) begin $display("FAIL version %08h", x.rdata); bad <= True; end
      end
      default: ph <= Done;
    endcase
    if (idStep < 3) idStep <= idStep + 1;
  endrule

  rule fin (ph == Done);
    if (!sawEip) begin
      $display("FAIL eip never went high");
      bad <= True;
    end
    if (bad || !sawEip) $display("FAILED");
    else $display("PASS plic: sources={nsrc} contexts={nctx} irqSet={irq_set} edgeTrig={edge_trig}");
    $finish((bad || !sawEip) ? 1 : 0);
  endrule
endmodule

endpackage
'''
(out / f"Plic{label}Tb.bsv").write_text(txt, encoding="utf-8")
print(f"  plic tb ready: sources={nsrc} contexts={nctx} irqSet={irq_set} edgeTrig={edge_trig}")
