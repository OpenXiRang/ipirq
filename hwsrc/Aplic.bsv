package Aplic;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import AplicTypes::*;
import PlicCore::*;

export AplicTypes::*;
export Aplic::*;

typedef enum {
  MSI_IDLE,
  MSI_REQ,
  MSI_WAIT_RSP
} MsiState deriving (Bits, Eq);

typedef struct {
  Bool     v;
  Bit#(10) id;
  Bit#(8)  pr;
} PrioCand deriving (Bits, Eq);

function PrioCand pickBest(PrioCand a, PrioCand b);
  if (!a.v) return b;
  else if (!b.v) return a;
  else if (b.pr < a.pr) return b;
  else return a;
endfunction

module mkAplicCore#(Bool aplicMsi)(AplicIfc#(aw, dw, sources, contexts))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 24, aw), Add#(_b, 32, dw),
              Add#(_c, sources, 63), Add#(_f, sources, 64), Add#(1, _d, sources),
              Add#(_e, 1, contexts));

  Reg#(Bool) ie <- mkConfigReg(False);
  Reg#(Bool) dm <- mkConfigReg(False);
  Reg#(Bool) msiErr <- mkConfigReg(False);
  Reg#(Bit#(32)) mmsiAddr <- mkConfigReg(0);

  Vector#(sources, Reg#(Bit#(3)))  srcMode <- replicateM(mkConfigReg(0));
  Vector#(sources, Reg#(Bit#(14))) tgtHart <- replicateM(mkConfigReg(0));
  Vector#(sources, Reg#(Bit#(11))) tgtEiid <- replicateM(mkConfigReg(0));

  Reg#(Bit#(64)) pend <- mkConfigReg(0);
  Reg#(Bit#(64)) enable <- mkConfigReg(0);
  Reg#(Bit#(64)) prevRaw <- mkReg(0);

  Vector#(contexts, Reg#(Bit#(1)))  idelivery  <- replicateM(mkConfigReg(0));
  Vector#(contexts, Reg#(Bit#(1)))  iforce     <- replicateM(mkConfigReg(0));
  Vector#(contexts, Reg#(Bit#(8)))  ithreshold <- replicateM(mkConfigReg(0));
  Vector#(contexts, Reg#(Bool))     eipR       <- replicateM(mkReg(False));
  Vector#(contexts, Reg#(Bit#(32))) topiR      <- replicateM(mkReg(0));

  Wire#(Bit#(sources)) srcIn <- mkBypassWire;

  Reg#(MsiState) msiState <- mkReg(MSI_IDLE);
  Reg#(RegReq#(32, 32)) msiReqR <- mkReg(RegReq { addr: 0, write: False, wdata: 0, wstrb: 0 });
  Wire#(Bool) msiRdyW <- mkDWire(False);
  Wire#(Bool) msiRspVW <- mkDWire(False);
  Wire#(RegRsp#(32)) msiRspW <- mkDWire(RegRsp { rdata: 0, err: False });

  RWire#(Bit#(1))                      clrErrW    <- mkRWire;
  RWire#(Bit#(6))                      clrSrcW    <- mkRWire;
  RWire#(Tuple2#(Bit#(1), Bit#(32)))   setIpW     <- mkRWire;
  RWire#(Bit#(10))                     setIpNumW  <- mkRWire;
  RWire#(Tuple2#(Bit#(1), Bit#(32)))   clrIpW     <- mkRWire;
  RWire#(Bit#(10))                     clrIpNumW  <- mkRWire;
  RWire#(Tuple2#(Bit#(1), Bit#(32)))   setIeW     <- mkRWire;
  RWire#(Bit#(10))                     setIeNumW  <- mkRWire;
  RWire#(Tuple2#(Bit#(1), Bit#(32)))   clrIeW     <- mkRWire;
  RWire#(Bit#(10))                     clrIeNumW  <- mkRWire;
  RWire#(Tuple2#(Bit#(4), Bit#(1)))    iforceW    <- mkRWire;
  RWire#(Bit#(4))                      claimCtxW  <- mkRWire;

  Bit#(64) validMask = ((64'h1 << valueOf(sources)) - 1) << 1;

  function Bit#(64) wordOf64(Bit#(64) v, Bit#(1) hi) =
      (hi == 1) ? zeroExtend(v[63:32]) : zeroExtend(v[31:0]);

  function Bit#(64) setWord64(Bit#(64) v, Bit#(1) hi, Bit#(32) x);
    if (hi == 1) return { v[63:32] | x, v[31:0] };
    else return { v[63:32], v[31:0] | x };
  endfunction

  function Bit#(64) clrWord64(Bit#(64) v, Bit#(1) hi, Bit#(32) x);
    if (hi == 1) return { v[63:32] & ~x, v[31:0] };
    else return { v[63:32], v[31:0] & ~x };
  endfunction

  function Bit#(64) rectInputs(Bit#(sources) rawIn);
    Bit#(64) o = 0;
    for (Integer s = 0; s < valueOf(sources); s = s + 1) begin
      Bit#(3) sm = srcMode[s];
      Bit#(1) v = rawIn[s];
      if (sm == 4 || sm == 6) o[s + 1] = v;
      else if (sm == 5 || sm == 7) o[s + 1] = ~v;
    end
    return o;
  endfunction

  function PrioCand bestForCtx(Bit#(14) cHart, Bit#(64) p, Bit#(64) e);
    function PrioCand mkCand(Integer s);
      Integer id = s + 1;
      Bool ok = (srcMode[s] != 0) && (p[id] == 1) && (e[id] == 1) && (tgtHart[s] == cHart);
      Bit#(8) pr = (tgtEiid[s][7:0] == 0) ? 8'd1 : tgtEiid[s][7:0];
      return PrioCand { v: ok, id: fromInteger(id), pr: pr };
    endfunction
    Vector#(sources, PrioCand) cands = genWith(mkCand);
    return fold(pickBest, cands);
  endfunction

  Bit#(64) curRect = rectInputs(srcIn);

  rule publish;
    for (Integer c = 0; c < valueOf(contexts); c = c + 1) begin
      if (ie && (!aplicMsi || !dm)) begin
        PrioCand b = bestForCtx(fromInteger(c), pend, enable);
        topiR[c] <= b.v ? { 6'h0, b.id, 8'h0, b.pr } : 0;
        Bool aboveThr = (ithreshold[c] == 0) || (b.pr < ithreshold[c]);
        eipR[c] <= (idelivery[c] == 1) && ((iforce[c] == 1) || (b.v && aboveThr));
      end else begin
        topiR[c] <= 0;
        eipR[c] <= False;
      end
    end
  endrule

  rule step;
    Bit#(64) rawShifted = zeroExtend(srcIn) << 1;
    Bit#(64) rise = rawShifted & ~prevRaw;
    Bit#(64) fall = ~rawShifted & prevRaw;
    prevRaw <= rawShifted;

    Bit#(64) clrMask = 0;
    Bit#(64) setMask = 0;
    Bit#(64) lvlMask = 0;
    Bit#(64) lvlVal  = 0;
    for (Integer s = 0; s < valueOf(sources); s = s + 1) begin
      Integer id = s + 1;
      Bit#(3) sm = srcMode[s];
      if (sm == 0) clrMask[id] = 1;
      else if (sm == 4 && rise[id] == 1) setMask[id] = 1;
      else if (sm == 5 && fall[id] == 1) setMask[id] = 1;
      else if (sm == 6) begin lvlMask[id] = 1; lvlVal[id] = rawShifted[id]; end
      else if (sm == 7) begin lvlMask[id] = 1; lvlVal[id] = ~rawShifted[id]; end
    end

    Bit#(64) nextP = ((pend & ~lvlMask) | (lvlVal & lvlMask) | setMask) & ~clrMask;
    Bit#(64) nextE = enable & ~clrMask;
    Bool nextMsiErr = isValid(clrErrW.wget) ? False : msiErr;

    if (clrSrcW.wget matches tagged Valid .s) begin
      nextP = nextP & ~(64'h1 << (zeroExtend(s) + 7'd1));
      nextE = nextE & ~(64'h1 << (zeroExtend(s) + 7'd1));
    end

    if (setIpW.wget matches tagged Valid {.hi, .v})
      nextP = setWord64(nextP, hi, v) & validMask;
    if (setIpNumW.wget matches tagged Valid .id)
      if (id != 0 && id <= fromInteger(valueOf(sources))) nextP = nextP | (64'h1 << id);
    if (clrIpW.wget matches tagged Valid {.hi, .v})
      nextP = clrWord64(nextP, hi, v) & validMask;
    if (clrIpNumW.wget matches tagged Valid .id)
      if (id != 0 && id <= fromInteger(valueOf(sources))) nextP = nextP & ~(64'h1 << id);

    if (setIeW.wget matches tagged Valid {.hi, .v})
      nextE = setWord64(nextE, hi, v) & validMask;
    if (setIeNumW.wget matches tagged Valid .id)
      if (id != 0 && id <= fromInteger(valueOf(sources))) nextE = nextE | (64'h1 << id);
    if (clrIeW.wget matches tagged Valid {.hi, .v})
      nextE = clrWord64(nextE, hi, v) & validMask;
    if (clrIeNumW.wget matches tagged Valid .id)
      if (id != 0 && id <= fromInteger(valueOf(sources))) nextE = nextE & ~(64'h1 << id);

    Vector#(contexts, Bit#(1)) nextForce = readVReg(iforce);
    if (iforceW.wget matches tagged Valid {.c, .v}) nextForce[c] = v;

    if (claimCtxW.wget matches tagged Valid .c) begin
      Bit#(10) cid = topiR[c][25:16];
      if (cid != 0) nextP = nextP & ~(64'h1 << cid);
      else nextForce[c] = 0;
    end
    writeVReg(iforce, nextForce);

    if (aplicMsi) begin
      case (msiState)
        MSI_IDLE: begin
          if (ie && dm) begin
            Bit#(64) readyMsi = nextP & nextE & validMask;
            Bit#(10) msiId = 0;
            Bit#(14) msiHart = 0;
            Bit#(11) msiEiid = 0;
            for (Integer s = 0; s < valueOf(sources); s = s + 1) begin
              Integer id = s + 1;
              if (msiId == 0 && srcMode[s] != 0 && readyMsi[id] == 1) begin
                msiId = fromInteger(id);
                msiHart = tgtHart[s];
                msiEiid = tgtEiid[s];
              end
            end
            if (msiId != 0) begin
              nextP = nextP & ~(64'h1 << msiId);
              msiReqR <= RegReq {
                addr: { mmsiAddr[31:12], 12'h0 } + (zeroExtend(msiHart) << 12),
                write: True,
                wdata: zeroExtend(msiEiid),
                wstrb: 4'hF
              };
              msiState <= MSI_REQ;
            end
          end
        end
        MSI_REQ: begin
          if (msiRdyW) begin
            if (msiRspVW) begin
              if (msiRspW.err || (msiRspW.rdata != 0 && False)) nextMsiErr = True;
              msiState <= MSI_IDLE;
            end else begin
              msiState <= MSI_WAIT_RSP;
            end
          end
        end
        MSI_WAIT_RSP: begin
          if (msiRspVW) begin
            if (msiRspW.err || (msiRspW.rdata != 0 && False)) nextMsiErr = True;
            msiState <= MSI_IDLE;
          end
        end
      endcase
    end

    msiErr <= nextMsiErr;
    pend <= nextP & validMask;
    enable <= nextE & validMask;
  endrule

  Bit#(8) src8 = fromInteger(valueOf(sources));
  Bit#(8) ctx8 = fromInteger(valueOf(contexts));

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(24) a = truncate(req.addr);
      Bit#(32) wd = truncate(req.wdata);
      Bit#(32) rd = 0;
      if (a == 24'h000000) begin
        rd = { 1'b1, pack(msiErr), 21'h0, pack(ie), 5'h0, pack(aplicMsi && dm), 2'b00 };
        if (req.write) begin
          ie <= (wd[8] == 1);
          if (aplicMsi) dm <= (wd[2] == 1);
          if (wd[30] == 1) clrErrW.wset(1);
        end
      end else if (a >= 24'h000004 && a <= 24'h0000FC) begin
        Bit#(6) s = truncate((a - 4) >> 2);
        Bit#(7) s7 = zeroExtend(s);
        if (s7 < fromInteger(valueOf(sources))) begin
          rd = zeroExtend(srcMode[s]);
          if (req.write) begin
            Bit#(3) sm = wd[2:0];
            Bit#(3) cleanSm = (sm == 0 || sm == 1 || sm >= 4) ? sm : 0;
            srcMode[s] <= cleanSm;
            if (cleanSm == 0) clrSrcW.wset(s);
          end
        end
      end else if (aplicMsi && a == 24'h001BC0) begin
        rd = mmsiAddr;
        if (req.write) mmsiAddr <= { wd[31:12], 12'h0 };
      end else if (a == 24'h001C00 || a == 24'h001C04) begin
        Bit#(1) hi = a[2];
        rd = truncate(wordOf64(pend, hi));
        if (req.write) setIpW.wset(tuple2(hi, wd));
      end else if (a == 24'h001CDC || a == 24'h002000) begin
        if (req.write) setIpNumW.wset(truncate(wd));
      end else if (a == 24'h001D00 || a == 24'h001D04) begin
        Bit#(1) hi = a[2];
        rd = truncate(wordOf64(curRect, hi));
        if (req.write) clrIpW.wset(tuple2(hi, wd));
      end else if (a == 24'h001DDC) begin
        if (req.write) clrIpNumW.wset(truncate(wd));
      end else if (a == 24'h001E00 || a == 24'h001E04) begin
        Bit#(1) hi = a[2];
        rd = truncate(wordOf64(enable, hi));
        if (req.write) setIeW.wset(tuple2(hi, wd));
      end else if (a == 24'h001EDC) begin
        if (req.write) setIeNumW.wset(truncate(wd));
      end else if (a == 24'h001F00 || a == 24'h001F04) begin
        Bit#(1) hi = a[2];
        if (req.write) clrIeW.wset(tuple2(hi, wd));
      end else if (a == 24'h001FDC) begin
        if (req.write) clrIeNumW.wset(truncate(wd));
      end else if (a >= 24'h003004 && a <= 24'h0030FC) begin
        Bit#(6) s = truncate((a - 24'h003004) >> 2);
        Bit#(7) s7 = zeroExtend(s);
        if (s7 < fromInteger(valueOf(sources))) begin
          rd = { tgtHart[s], 7'h0, tgtEiid[s] };
          if (req.write) begin
            tgtHart[s] <= wd[31:18];
            tgtEiid[s] <= wd[10:0];
          end
        end
      end else if (a >= 24'h004000 && a < 24'h004200) begin
        Bit#(4) c = truncate((a - 24'h004000) >> 5);
        Bit#(5) c5 = zeroExtend(c);
        Bit#(5) off = truncate(a);
        if (c5 < fromInteger(valueOf(contexts))) begin
          if (off == 5'h00) begin
            rd = zeroExtend(idelivery[c]);
            if (req.write) idelivery[c] <= wd[0];
          end else if (off == 5'h04) begin
            rd = zeroExtend(iforce[c]);
            if (req.write) iforceW.wset(tuple2(c, wd[0]));
          end else if (off == 5'h08) begin
            rd = zeroExtend(ithreshold[c]);
            if (req.write) ithreshold[c] <= wd[7:0];
          end else if (off == 5'h18) begin
            rd = topiR[c];
          end else if (off == 5'h1C) begin
            rd = topiR[c];
            if (!req.write) claimCtxW.wset(c);
          end
        end
      end else if (a == 24'h3FFFF4) begin
        rd = 32'h0600_0011;
      end else if (a == 24'h3FFFF8) begin
        rd = { 12'h0, pack(aplicMsi), 1'b1, 2'b00, ctx8, src8 };
      end else if (a == 24'h3FFFFC) begin
        rd = 32'h0001_0000;
      end
      return RegRsp { rdata: zeroExtend(rd), err: False };
    endmethod
  endinterface

  interface AplicPins pins;
    method Action src(Bit#(sources) v); srcIn._write(v); endmethod
  endinterface

  interface RegManager msi;
    method Bool valid = aplicMsi && (msiState == MSI_REQ);
    method RegReq#(32, 32) req = msiReqR;
    method Action ready(Bool r); msiRdyW._write(r); endmethod
    method Action resp(Bool v, RegRsp#(32) x);
      msiRspVW._write(v);
      msiRspW._write(x);
    endmethod
  endinterface

  method Bit#(contexts) eip;
    Bit#(contexts) o = 0;
    for (Integer c = 0; c < valueOf(contexts); c = c + 1)
      if (eipR[c]) o[c] = 1;
    return o;
  endmethod
endmodule

module mkAplic#(AplicCfg cfg)(AplicIfc#(aw, dw, sources, contexts))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 24, aw), Add#(_b, 32, dw),
              Add#(_h, 3, dw), Add#(_c, sources, 63), Add#(_f, sources, 64),
              Add#(1, _d, sources), Add#(_e, 1, contexts),
              Add#(_g, TLog#(TAdd#(contexts, 1)), 24));
  if (cfg.mode == "plic") begin
    AplicIfc#(aw, dw, sources, contexts) m <- mkPlicCore(cfg);
    return m;
  end else begin
    AplicIfc#(aw, dw, sources, contexts) m <- mkAplicCore(cfg.aplicMsi);
    return m;
  end
endmodule

endpackage
