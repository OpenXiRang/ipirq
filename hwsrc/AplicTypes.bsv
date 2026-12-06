package AplicTypes;

import RegIf::*;

typedef struct {
  String mode;
  Bool aplicMsi;
  Bool irqSet;
  Bool edgeTrig;
} AplicCfg;

interface AplicPins#(numeric type sources);
  (* always_ready, always_enabled, prefix = "" *)
  method Action src((* port = "irq_in" *) Bit#(sources) v);
endinterface

interface AplicIfc#(numeric type aw, numeric type dw,
                    numeric type sources, numeric type contexts);
  interface RegIf#(aw, dw) regs;
  interface AplicPins#(sources) pins;
  interface RegManager#(32, 32) msi;
  (* always_ready *) method Bit#(contexts) eip;
endinterface

endpackage
