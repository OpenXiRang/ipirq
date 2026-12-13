package Imsic;

import Vector::*;
import RegIf::*;
import ImsicSel::*;

typedef struct {
  Integer ids;
  Bool plicBypass;
} ImsicCfg;

interface ImsicHart;
  interface RegIf#(8, 32) csr;
  (* always_ready *) method Bit#(32) topei;
  (* always_ready *) method Action   claim;
  (* always_ready *) method Bool     meip;
endinterface

interface ImsicCore#(numeric type ids);
  interface RegIf#(12, 32) regs;
  interface ImsicHart      hart;
endinterface

interface ImsicIfc#(numeric type aw, numeric type dw);
  interface RegIf#(aw, dw) regs;
  interface ImsicHart      hart;
endinterface

module mkImsicOf#(Bool plicBypass)(ImsicCore#(ids))
  provisos (Add#(ids, 1, n), Add#(1, _a, n), Add#(n, _b, 2048));

  Integer idsN = idsChecked(valueOf(ids));

  Reg#(Bit#(n))  eip <- mkReg(0);
  Reg#(Bit#(n))  eie <- mkReg(0);
  Reg#(Bit#(11)) thr <- mkReg(0);
  // 0 = disabled, 1 = enabled, 2 = 0x4000_0000 (PLIC/APLIC bypass)
  Reg#(Bit#(2))  dlv <- mkReg(0);

  RWire#(Bit#(11))                   setW   <- mkRWire;
  RWire#(Tuple2#(Bit#(6), Bit#(32))) eipW   <- mkRWire;
  RWire#(Tuple2#(Bit#(6), Bit#(32))) eieW   <- mkRWire;
  RWire#(Bit#(11))                   thrW   <- mkRWire;
  RWire#(Bit#(2))                    dlvW   <- mkRWire;
  PulseWire                          claimP <- mkPulseWire;

  function Bit#(32) wordOf(Bit#(n) v, Bit#(6) k);
    Bit#(2048) w = zeroExtend(v);
    return truncate(w >> {k, 5'b0});
  endfunction
  function Bit#(n) wordSet(Bit#(n) v, Bit#(6) k, Bit#(32) x);
    Bit#(2048) w = zeroExtend(v);
    Bit#(2048) m = zeroExtend(32'hFFFF_FFFF) << {k, 5'b0};
    Bit#(2048) y = zeroExtend(x) << {k, 5'b0};
    return truncate((w & ~m) | (y & m));
  endfunction

  Bit#(n) pv = eip;
  Bit#(n) ev = eie;
  function Bool isLive(Integer i) =
    pv[i] == 1 && ev[i] == 1 && i != 0 && (thr == 0 || fromInteger(i) < thr);
  Vector#(n, Bool) live = genWith(isLive);
  Bit#(11) top = lowest(live);

  rule step;
    Bit#(n) p   = eip;
    Bit#(n) e   = eie;
    Bit#(n) one = 1;
    if (eipW.wget matches tagged Valid {.k, .x}) p = wordSet(p, k, x);
    if (eieW.wget matches tagged Valid {.k, .x}) e = wordSet(e, k, x);
    if (claimP) p = p & ~(one << top);
    if (setW.wget matches tagged Valid .i) p = p | (one << i);
    p[0] = 0;
    e[0] = 0;
    eip <= p;
    eie <= e;
    if (thrW.wget matches tagged Valid .t) thr <= t;
    if (dlvW.wget matches tagged Valid .d) dlv <= d;
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(32)) access(RegReq#(12, 32) r);
      Bool whole = r.addr[1:0] == 0 && (!r.write || r.wstrb == 4'hF);
      if (whole && r.write && r.addr == 12'h000 && r.wdata != 0 && r.wdata <= fromInteger(idsN))
        setW.wset(truncate(r.wdata));
      return RegRsp { rdata: 0, err: !whole };
    endmethod
  endinterface

  interface ImsicHart hart;
    interface RegIf csr;
      method ActionValue#(RegRsp#(32)) access(RegReq#(8, 32) r);
        Bit#(8)  s  = r.addr;
        Bit#(32) rd = 0;
        if (s == 8'h70) begin
          rd = (dlv == 2) ? 32'h4000_0000 : ((dlv == 1) ? 1 : 0);
          if (r.write) begin
            if (r.wdata == 0) dlvW.wset(0);
            else if (r.wdata == 1) dlvW.wset(1);
            else if (plicBypass && r.wdata == 32'h4000_0000) dlvW.wset(2);
          end
        end else if (s == 8'h72) begin
          rd = zeroExtend(thr);
          if (r.write && r.wdata <= fromInteger(idsN)) thrW.wset(truncate(r.wdata));
        end else if (s >= 8'h80 && s <= 8'hBF) begin
          Bit#(6) k = truncate(s - 8'h80);
          rd = wordOf(eip, k);
          if (r.write) eipW.wset(tuple2(k, r.wdata));
        end else if (s >= 8'hC0) begin
          Bit#(6) k = truncate(s - 8'hC0);
          rd = wordOf(eie, k);
          if (r.write) eieW.wset(tuple2(k, r.wdata));
        end
        return RegRsp { rdata: rd, err: False };
      endmethod
    endinterface
    method Bit#(32) topei = topeiOf(top);
    method Action claim = claimP.send;
    method Bool meip = (dlv == 1) && top != 0;
  endinterface
endmodule

module mkImsic#(ImsicCfg cfg)(ImsicIfc#(aw, dw))
  provisos (Add#(0, aw, 12), Add#(0, dw, 32));
  RegIf#(12, 32) regsIfc;
  ImsicHart      hartIfc;
  if (cfg.ids == 255) begin
    ImsicCore#(255) c <- mkImsicOf(cfg.plicBypass);
    regsIfc = c.regs;
    hartIfc = c.hart;
  end else if (cfg.ids == 127) begin
    ImsicCore#(127) c <- mkImsicOf(cfg.plicBypass);
    regsIfc = c.regs;
    hartIfc = c.hart;
  end else begin
    ImsicCore#(63) c <- mkImsicOf(cfg.plicBypass);
    regsIfc = c.regs;
    hartIfc = c.hart;
  end
  interface regs = regsIfc;
  interface hart = hartIfc;
endmodule

endpackage
