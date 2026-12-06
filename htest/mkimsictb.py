"""imsic behavior testbench generator."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs", {})
ids = int(k.get("ids", 63))
plic_bypass = bool(k.get("plicBypass", False))

top_word = ids // 32
oob_word = top_word + 1
top_eip_sel = f"8'h{0x80 + top_word:02X}"
top_eie_sel = f"8'h{0xC0 + top_word:02X}"
oob_eip_sel = f"8'h{0x80 + oob_word:02X}"
top_val = f"32'h{(ids << 16) | ids:08X}"

bypass_check = ("""
    cw(8'h70, 32'h4000_0000);
    cr(8'h70); chk("eidelivery accepts 0x40000000 when plicBypass=True", rv, 32'h4000_0000);
    chk("meip stays low in plicBypass mode", zeroExtend(pack(d.hart.meip)), 0);
    cw(8'h70, 0);
""" if plic_bypass else """
    cw(8'h70, 32'h4000_0000);
    cr(8'h70); chk("eidelivery rejects 0x40000000 when plicBypass=False", rv, 0);
""")

verdict = f"ids={ids} plicBypass={plic_bypass}"

TEMPLATE = r'''package Imsic@L@Tb;

import StmtFSM::*;
import RegIf::*;
import Imsic::*;

(* synthesize *)
module mkImsic@L@Tb(Empty);
  ImsicIfc#(12, 32) d <- mkImsic(ImsicCfg { ids: @IDS@, plicBypass: @BYPASS@ });

  Reg#(Bit#(32)) rv      <- mkReg(0);
  Reg#(Bool)     lastErr <- mkReg(False);
  Reg#(Bool)     bad     <- mkReg(False);
  Reg#(Bit#(32)) cyc     <- mkReg(0);

  function Action mm(Bit#(12) a, Bit#(32) v, Bit#(4) s) = action
    let x <- d.regs.access(RegReq { addr: a, write: True, wdata: v, wstrb: s });
    lastErr <= x.err;
  endaction;
  function Action mmr(Bit#(12) a) = action
    let x <- d.regs.access(RegReq { addr: a, write: False, wdata: 0, wstrb: 4'hF });
    rv <= x.rdata;
    lastErr <= x.err;
  endaction;
  function Action cw(Bit#(8) sel, Bit#(32) v) = action
    let x <- d.hart.csr.access(RegReq { addr: sel, write: True, wdata: v, wstrb: 4'hF });
  endaction;
  function Action cr(Bit#(8) sel) = action
    let x <- d.hart.csr.access(RegReq { addr: sel, write: False, wdata: 0, wstrb: 4'hF });
    rv <= x.rdata;
  endaction;
  function Action chk(String what, Bit#(32) got, Bit#(32) want) = action
    if (got != want) begin
      $display("FAIL %s: got %08h want %08h", what, got, want);
      bad <= True;
    end
  endaction;

  Stmt test = seq
    mm(12'h000, 5, 4'hF);
    cr(8'h80);  chk("seteipnum_le 5 sets bit 5 of eip0", rv, 32'h20);
    mm(12'h000, 0, 4'hF);
    mm(12'h000, @IDS_PLUS_1@, 4'hF);
    mm(12'h000, 1000, 4'hF);
    cr(8'h80);  chk("invalid identities leave eip0 alone", rv, 32'h20);
    cr(@TOP_EIP_SEL@); chk("top eip word after invalid writes", rv, 0);
    mm(12'h000, @IDS@, 4'hF);
    cr(@TOP_EIP_SEL@); chk("top identity accepted", rv, 32'h8000_0000);
    cw(@TOP_EIP_SEL@, 0);
    mm(12'h004, 7, 4'hF);
    cr(8'h80);  chk("seteipnum_be is ignored on a little-endian system", rv, 32'h20);
    mm(12'h000, 9, 4'h1);
    chk("a one-byte write to seteipnum_le answers an error", zeroExtend(pack(lastErr)), 1);
    mm(12'h001, 9, 4'hF);
    chk("a misaligned write answers an error", zeroExtend(pack(lastErr)), 1);
    cr(8'h80);  chk("the partial and misaligned writes leave eip0 alone", rv, 32'h20);
    mmr(12'h000); chk("seteipnum_le reads zero", rv, 0);
    mmr(12'h004); chk("seteipnum_be reads zero", rv, 0);
    mmr(12'h008); chk("a reserved word reads zero", rv, 0);
    chk("a reserved word reads without an error", zeroExtend(pack(lastErr)), 0);

    cw(8'hC0, 32'h28);
    mm(12'h000, 3, 4'hF);
    chk("identities 3 and 5 pending and enabled report 3", d.hart.topei, 32'h0003_0003);
    cw(8'h72, 3);
    chk("eithreshold 3 hides 3 and 5", d.hart.topei, 0);
    cw(8'h72, 4);
    chk("eithreshold 4 lets 3 through", d.hart.topei, 32'h0003_0003);
    cw(8'h72, 0);

    cw(8'h70, 0);
    chk("eidelivery 0 holds meip low", zeroExtend(pack(d.hart.meip)), 0);
    chk("eidelivery does not affect topei", d.hart.topei, 32'h0003_0003);
    cw(8'h70, 7);
    cr(8'h70);  chk("eidelivery keeps 0 when 7 is written", rv, 0);
    @BYPASS_CHECK@
    cw(8'h70, 1);
    chk("eidelivery 1 raises meip with 3 pending", zeroExtend(pack(d.hart.meip)), 1);

    cw(8'hC0, 32'h2A);
    action d.hart.claim; mm(12'h000, 1, 4'hF); endaction
    cr(8'h80);  chk("claiming 3 while 1 arrives clears only 3", rv, 32'h22);
    chk("after the claim 1 is reported", d.hart.topei, 32'h0001_0001);
    action d.hart.claim; mm(12'h000, 1, 4'hF); endaction
    cr(8'h80);  chk("claiming 1 while 1 arrives again keeps it pending", rv, 32'h22);
    d.hart.claim;
    d.hart.claim;
    cr(8'h80);  chk("two more claims clear 1 and then 5", rv, 0);
    chk("nothing left to report", d.hart.topei, 0);
    chk("and meip drops", zeroExtend(pack(d.hart.meip)), 0);

    cw(8'h71, 32'hFFFF_FFFF);
    cr(8'h71);  chk("reserved select 0x71 reads zero", rv, 0);
    cr(8'h73);  chk("reserved select 0x73 reads zero", rv, 0);
    cw(8'h80, 1);
    cr(8'h80);  chk("bit 0 of eip0 is read-only zero", rv, 0);
    cw(@OOB_EIP_SEL@, 32'hFFFF_FFFF);
    cr(@OOB_EIP_SEL@); chk("out-of-range eip word reads zero", rv, 0);
    cw(@TOP_EIE_SEL@, 32'hFFFF_FFFF);
    cr(@TOP_EIE_SEL@); chk("top eie word holds upper identities", rv, 32'hFFFF_FFFF);
    cw(@TOP_EIP_SEL@, 32'h8000_0000);
    chk("top identity pending and enabled is reported", d.hart.topei, @TOP_VAL@);
  endseq;

  FSM fsm <- mkFSM(test);
  Reg#(Bool) started <- mkReg(False);

  rule go (!started);
    started <= True;
    fsm.start;
  endrule

  rule count;
    cyc <= cyc + 1;
    if (cyc > 2000) begin
      $display("TIMEOUT");
      $finish(1);
    end
  endrule

  rule fin (started && fsm.done);
    if (bad) $display("FAILED");
    else $display("PASS imsic: @VERDICT@");
    $finish(bad ? 1 : 0);
  endrule
endmodule

endpackage
'''

txt = (TEMPLATE.replace("@L@", label)
       .replace("@IDS@", str(ids))
       .replace("@IDS_PLUS_1@", str(ids + 1))
       .replace("@BYPASS@", "True" if plic_bypass else "False")
       .replace("@BYPASS_CHECK@", bypass_check)
       .replace("@TOP_EIP_SEL@", top_eip_sel)
       .replace("@TOP_EIE_SEL@", top_eie_sel)
       .replace("@OOB_EIP_SEL@", oob_eip_sel)
       .replace("@TOP_VAL@", top_val)
       .replace("@VERDICT@", verdict))

(out / f"Imsic{label}Tb.bsv").write_text(txt, encoding="utf-8")
print(f"  imsic tb ready: ids={ids} plicBypass={plic_bypass}")
