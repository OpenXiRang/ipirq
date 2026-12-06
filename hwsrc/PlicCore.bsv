package PlicCore;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import AplicRegs::*;
import AplicTypes::*;
import Prio::*;

function Reg#(t) roReg(t init) = interface Reg;
  method t _read = init;
  method Action _write(t _) = noAction;
endinterface;

module mkPlicCore#(AplicCfg cfg)(AplicIfc#(aw, dw, sources, contexts))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 24, aw), Add#(_b, 3, dw),
              Add#(_c, 32, dw), Add#(_d, sources, 63),
              Add#(_e, TLog#(TAdd#(contexts, 1)), 24),
              Add#(_f, sources, 64), Add#(1, _g, sources));

  AplicRegsIfc#(aw, dw, sources, contexts) r <- mkAplicRegs(
      AplicRegsCfg { irqSet: cfg.irqSet, edgeTrig: cfg.edgeTrig });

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
    r.cap_in({ 12'h0, 1'b0, 1'b0, pack(cfg.edgeTrig), pack(cfg.irqSet), ctx8, src8 });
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

  interface AplicPins pins;
    method Action src(Bit#(sources) v); srcIn._write(v); endmethod
  endinterface

  interface RegManager msi;
    method Bool valid = False;
    method RegReq#(32, 32) req = RegReq { addr: 0, write: False, wdata: 0, wstrb: 0 };
    method Action ready(Bool _) = noAction;
    method Action resp(Bool _, RegRsp#(32) __) = noAction;
  endinterface

  method Bit#(contexts) eip;
    Bit#(contexts) o = 0;
    for (Integer c = 0; c < valueOf(contexts); c = c + 1)
      if (eipR[c]) o[c] = 1;
    return o;
  endmethod
endmodule

endpackage
