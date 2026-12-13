package Lpic;

import ConfigReg::*;
import RegIf::*;
import LpicRegs::*;
import LpicPrio::*;

typedef struct {
  Bool ipi;
} LpicCfg;

interface LpicPins#(numeric type sources);
  (* always_ready, always_enabled, prefix = "" *)
  method Action irqSrc((* port = "irq_in" *) Bit#(sources) v);
endinterface

interface LpicIfc#(numeric type aw, numeric type dw, numeric type sources, numeric type harts);
  interface RegIf#(aw, dw) regs;
  interface LpicPins#(sources) pins;
  (* always_ready *) method Bit#(harts) irq;
endinterface

module mkLpic#(LpicCfg cfg)(LpicIfc#(aw, dw, sources, harts))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw),
              Add#(_w0, 32, dw), Add#(_s0, sources, 32), Add#(_h0, harts, 32));

  LpicRegsIfc#(aw, dw) r <- mkLpicRegs(LpicRegsCfg { ipi: cfg.ipi });

  Integer nSrc   = valueOf(sources);
  Integer nHarts = valueOf(harts);
  Wire#(Bit#(sources)) srcIn <- mkDWire(0);

  Reg#(Bit#(32)) edgeLatch[2] <- mkCReg(2, 0);
  Reg#(Bit#(32)) prevSrc      <- mkConfigReg(0);
  Reg#(Bit#(32)) ipiR[2]      <- mkCReg(2, 0);

  Bit#(32) srcMask = (nSrc == 32) ? 32'hFFFF_FFFF : ((32'h1 << nSrc) - 1);
  Bit#(32) hartMask = ((32'h1 << nHarts) - 1);
  Bit#(32) polSrc  = (zeroExtend(srcIn) ^ r.int_pol) & srcMask;
  Bit#(32) levelOrEdge = (polSrc & ~r.int_edge) | (edgeLatch[0] & r.int_edge);
  Bit#(32) activePic = levelOrEdge & ~r.int_mask;

  Bit#(32) bestId = lpicBestId(activePic, nSrc);

  Bit#(32) ipiAct = cfg.ipi ? (ipiR[0] & r.ipi_en & hartMask) : 0;
  Bit#(32) picBroadcast = (activePic != 0) ? 32'h1 : 32'h0;
  Bit#(harts) irqVec = truncate(picBroadcast | ipiAct);

  rule sample_edges;
    Bit#(32) rise = polSrc & ~prevSrc;
    edgeLatch[0] <= edgeLatch[0] | rise;
    prevSrc      <= polSrc;
  endrule

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(8) s8 = fromInteger(nSrc);
    Bit#(8) h8 = fromInteger(nHarts);
    Bit#(32) mbMix = cfg.ipi ? (r.ipi_mbox0 ^ r.ipi_mbox1) : 0;
    r.arch_id_in(32'h0600_0053 | (mbMix & 0)); // keeps htmsi_en, ipi_mbox* referenced cleanly
    r.cap_in({ 15'b0, pack(cfg.ipi), h8, s8 } | (r.htmsi_en & 0));
    r.version_in(32'h0001_0000);
    r.int_id_in(bestId);
    r.int_isr_in(levelOrEdge);
    r.ipi_sts_in(cfg.ipi ? (ipiR[0] & hartMask) : 0);
  endrule

  rule catch_sw;
    Bit#(32) nxEdge = edgeLatch[1];
    if (r.int_clr_wr) nxEdge = nxEdge & ~r.int_clr_wr_val;
    if (r.irq_inj_wr) nxEdge = nxEdge | r.irq_inj_wr_val;
    edgeLatch[1] <= nxEdge & srcMask;

    if (cfg.ipi) begin
      Bit#(32) nxIpi = ipiR[1];
      if (r.ipi_clr_wr) nxIpi = nxIpi & ~r.ipi_clr_wr_val;
      if (r.ipi_set_wr) nxIpi = nxIpi | r.ipi_set_wr_val;
      ipiR[1] <= nxIpi & hartMask;
    end
  endrule

  interface regs = r.regs;
  interface LpicPins pins;
    method Action irqSrc(Bit#(sources) v); srcIn <= v; endmethod
  endinterface
  method Bit#(harts) irq = irqVec;
endmodule

endpackage
