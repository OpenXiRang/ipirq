package Evunit;

import ConfigReg::*;
import RegIf::*;
import EvMask::*;
import EvunitRegs::*;

typedef struct {
  Bool hwBarrier;
} EvunitCfg deriving (Bits, Eq);

interface EvunitIfc#(numeric type aw, numeric type dw, numeric type cores);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkEvunit#(EvunitCfg cfg)(EvunitIfc#(aw, dw, cores))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  EvunitRegsIfc#(aw, dw) r <- mkEvunitRegs;
  Integer nCores = valueOf(cores);
  Bit#(16) nc16 = fromInteger(nCores);

  Reg#(Bit#(32)) pendR <- mkConfigReg(0);
  Reg#(Bit#(8))  barR  <- mkConfigReg(0);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(32) masked = pendingMasked(pendR, r.mask);
    Bool irqPend = (masked != 0);
    Bool barRel = cfg.hwBarrier && barrierMet(barR, r.bar_cfg[7:0]);
    Bit#(8) arrCnt = popCount8(barR);
    r.arch_id_in(32'h0600_0087);
    r.cap_in({ 15'b0, pack(cfg.hwBarrier), nc16 });
    r.version_in(32'h0001_0000);
    r.ev_pend_in(masked);
    r.sts_in({ 16'b0, arrCnt, 6'b0, pack(barRel), pack(irqPend) });
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && r.ctrl[0] == 1'b1) begin
        Bit#(32) v = truncate(req.wdata);
        if (a == 8'h08) pendR <= pendR | v;
        else if (a == 8'h0C) pendR <= pendR & ~v;
        else if (a == 8'h14) begin
          if (v[16] == 1'b1) barR <= 0;
          else barR <= barR | v[7:0];
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = (pendingMasked(pendR, r.mask) != 0) && (r.ctrl[1] == 1'b1);
endmodule

endpackage
