package Plic;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import PlicRegs::*;
import Prio::*;

function Reg#(t) roReg(t init) = interface Reg;
  method t _read = init;
  method Action _write(t _) = noAction;
endinterface;

// 本包不认识任何总线：对外只给中立的 RegIf，接哪种总线由 wrap 或装配决定。
typedef struct {
  Bool irqSet;
  Bool edgeTrig;
} PlicCfg;

interface PlicPins#(numeric type sources);
  (* always_ready, always_enabled, prefix = "" *)
  method Action src((* port = "irq_in" *) Bit#(sources) v);
endinterface

interface PlicIfc#(numeric type aw, numeric type dw,
                   numeric type sources, numeric type contexts);
  interface RegIf#(aw, dw) regs;
  interface PlicPins#(sources) pins;
  (* always_ready *) method Bit#(contexts) eip;
endinterface

// 源数上限 63：待决与使能按中断号排在两个 32 位字里，第 0 位不是源（手册 10.4）
module mkPlic#(PlicCfg cfg)(PlicIfc#(aw, dw, sources, contexts))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 24, aw), Add#(_b, 3, dw),
              Add#(_c, 32, dw), Add#(_d, sources, 63),
              Add#(_e, TLog#(TAdd#(contexts, 1)), 24),
              Add#(_f, sources, 64), Add#(1, _g, sources));

  PlicRegsIfc#(aw, dw, sources, contexts) r <- mkPlicRegs(
      PlicRegsCfg { irqSet: cfg.irqSet, edgeTrig: cfg.edgeTrig });

  Wire#(Bit#(sources)) srcIn <- mkBypassWire;
  Reg#(Bit#(64)) inflight <- mkConfigReg(0);
  Vector#(contexts, Reg#(Bit#(64))) held <- replicateM(mkConfigReg(0));

  Reg#(Bit#(64)) swPend = roReg(0);
  if (cfg.irqSet) swPend <- mkConfigReg(0);
  Wire#(Maybe#(Bit#(32))) swSetLoW <- mkDWire(tagged Invalid);
  Wire#(Maybe#(Bit#(32))) swSetHiW <- mkDWire(tagged Invalid);

  Reg#(Bit#(64)) prevSrc = roReg(0);
  Reg#(Bit#(64)) edgePend[2];
  edgePend[0] = roReg(0);
  edgePend[1] = roReg(0);
  if (cfg.edgeTrig) begin
    prevSrc <- mkConfigReg(0);
    edgePend <- mkCReg(2, 0);
  end

  Vector#(contexts, Wire#(Bit#(32))) best <- replicateM(mkDWire(0));
  Vector#(contexts, Reg#(Bool)) eipR <- replicateM(mkReg(False));

  function Bit#(64) idBits(Bit#(sources) v) = zeroExtend(v) << 1;
  Bit#(64) validMask = ((64'h1 << valueOf(sources)) - 1) << 1;

  function Vector#(contexts, Tuple2#(Bit#(32), Bit#(3)))
           arbitrate(Bit#(64) pend);
    function Tuple2#(Bit#(32), Bit#(3)) ctx(Integer c);
      function Bool live(Integer s) = pend[s + 1] == 1 && r.enable[c][s + 1] == 1;
      return highest(genWith(live), r.prio);
    endfunction
    return genWith(ctx);
  endfunction

  Bit#(8) src8 = fromInteger(valueOf(sources));
  Bit#(8) ctx8 = fromInteger(valueOf(contexts));
  rule drive_id;
    r.arch_id_in(32'h0600_0011);
    r.cap_in({ 14'h0, pack(cfg.edgeTrig), pack(cfg.irqSet), ctx8, src8 });
    r.version_in(32'h0001_0000);
  endrule

  rule publish;
    Bit#(64) rawSrc = idBits(srcIn);
    Bit#(64) srcEff = rawSrc;
    if (cfg.edgeTrig) begin
      Bit#(64) tm = { r.trig_mode_hi, r.trig_mode_lo };
      Bit#(64) rise = rawSrc & ~prevSrc;
      Bit#(64) nextEdge = (edgePend[0] | rise) & validMask;
      prevSrc <= rawSrc;
      edgePend[0] <= nextEdge;
      srcEff = (rawSrc & ~tm) | (nextEdge & tm);
    end
    Bit#(64) pend = (srcEff | swPend) & ~inflight & validMask;
    let b = arbitrate(pend);
    Vector#(contexts, Bit#(32)) ids = map(tpl_1, b);
    r.pending_in(pend);
    r.claim_in(ids);
    for (Integer c = 0; c < valueOf(contexts); c = c + 1) begin
      best[c] <= tpl_1(b[c]);
      eipR[c] <= tpl_1(b[c]) != 0 && tpl_2(b[c]) > r.thresh[c];
    end
  endrule

  Bool hasSwSet = cfg.irqSet && (isValid(swSetLoW) || isValid(swSetHiW));
  rule apply (r.claim_rd || r.claim_wr || hasSwSet);
    Bit#(64) swNew = swPend;
    if (cfg.irqSet) begin
      if (swSetLoW matches tagged Valid .lo) swNew[31:0] = swNew[31:0] | lo;
      if (swSetHiW matches tagged Valid .hi) swNew[63:32] = swNew[63:32] | hi;
      swNew = swNew & validMask;
    end

    if (r.claim_rd) begin
      let id = best[r.claim_rd_i];
      if (id != 0) begin
        inflight <= inflight | (64'h1 << id);
        held[r.claim_rd_i] <= held[r.claim_rd_i] | (64'h1 << id);
        if (cfg.irqSet) swNew = swNew & ~(64'h1 << id);
        if (cfg.edgeTrig) edgePend[1] <= edgePend[1] & ~(64'h1 << id);
      end
    end else if (r.claim_wr) begin
      Bit#(32) id = r.claim_wr_val;
      Bit#(64) h  = held[r.claim_wr_i];
      Bool ok = id != 0 && id <= fromInteger(valueOf(sources))
                && h[id] == 1;
      if (ok) begin
        inflight <= inflight & ~(64'h1 << id);
        held[r.claim_wr_i] <= h & ~(64'h1 << id);
      end
    end

    if (cfg.irqSet) swPend <= swNew;
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(24) a = truncate(req.addr);
      if (cfg.irqSet && req.write && a == 24'h001080) begin
        swSetLoW <= tagged Valid truncate(req.wdata);
        return RegRsp { rdata: 0, err: False };
      end else if (cfg.irqSet && req.write && a == 24'h001084) begin
        swSetHiW <= tagged Valid truncate(req.wdata);
        return RegRsp { rdata: 0, err: False };
      end else begin
        let rsp <- r.regs.access(req);
        return rsp;
      end
    endmethod
  endinterface

  interface PlicPins pins;
    method Action src(Bit#(sources) v); srcIn._write(v); endmethod
  endinterface
  method Bit#(contexts) eip;
    Bit#(contexts) o = 0;
    for (Integer c = 0; c < valueOf(contexts); c = c + 1)
      if (eipR[c]) o[c] = 1;
    return o;
  endmethod
endmodule

endpackage
