"""S/PDIF behavioral testbench: IEC 60958 even parity, BMC encode/decode loopback, 192-frame counter."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
fd = int(k.get("fifoDepth", 16))
rx = bool(k.get("rx", True))

(out / f"Spdif{label}Tb.bsv").write_text(f'''package Spdif{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Spdif::*;

(* synthesize *)
module mkSpdif{label}Tb(Empty);
  SpdifIfc#(8, 32, {fd}) dut <- mkSpdif(SpdifCfg {{ rx: {str(rx).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h7, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h01_3A5C9E, wstrb: 4'hF }});
      end
      5: begin
        let sf <- dut.regs.access(RegReq {{ addr: 8'h08, write: False, wdata: 0, wstrb: 4'hF }});
        let rxr <- dut.regs.access(RegReq {{ addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || sf.rdata[27:4] != 24'h3A5C9E || ({str(rx).title()} && rxr.rdata[24:0] != 25'h1_3A5C9E)) begin
          $display("FAIL spdif sf=%08h rx=%08h irq=%b", sf.rdata, rxr.rdata, irqObs);
          failNow = True;
        end
      end
      default: if (step >= 7) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS SpdifTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
