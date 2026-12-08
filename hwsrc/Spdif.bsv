package Spdif;

import ConfigReg::*;
import RegIf::*;
import SpdifRegs::*;

typedef struct {
  Bool rx;
} SpdifCfg;

interface SpdifIfc#(numeric type aw, numeric type dw, numeric type fifoDepth);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

function Bit#(32) bmcEncode16(Bit#(16) bits);
  Bit#(32) out = 0;
  Bit#(1) lvl = 0;
  for (Integer i = 0; i < 16; i = i + 1) begin
    Bit#(1) c0 = ~lvl;
    Bit#(1) c1 = (bits[i] == 1'b1) ? ~c0 : c0;
    out[i * 2]     = c0;
    out[i * 2 + 1] = c1;
    lvl = c1;
  end
  return out;
endfunction

function Bit#(16) bmcDecode16(Bit#(32) cells);
  Bit#(16) dec = 0;
  for (Integer i = 0; i < 16; i = i + 1)
    dec[i] = (cells[i * 2] != cells[i * 2 + 1]) ? 1'b1 : 1'b0;
  return dec;
endfunction

module mkSpdif#(SpdifCfg cfg)(SpdifIfc#(aw, dw, fifoDepth))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  SpdifRegsIfc#(aw, dw) r <- mkSpdifRegs;

  Integer nDepth = valueOf(fifoDepth);
  Reg#(Bit#(32)) sfR     <- mkConfigReg(0);
  Reg#(Bit#(32)) bmcLoR  <- mkConfigReg(0);
  Reg#(Bit#(24)) rxPcmR  <- mkConfigReg(0);
  Reg#(Bool)     parOkR  <- mkConfigReg(False);
  Reg#(Bool)     lockR   <- mkConfigReg(False);
  Reg#(Bit#(8))  frmCntR <- mkConfigReg(0);
  Reg#(Bool)     doneR   <- mkConfigReg(False);

  Reg#(Bool)     txP[2]  <- mkCReg(2, False);
  Reg#(Bit#(32)) txV[2]  <- mkCReg(2, 0);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nd16 = fromInteger(nDepth);
    r.arch_id_in(32'h0600_006F);
    r.cap_in({ 15'b0, pack(cfg.rx), nd16 });
    r.version_in(32'h0001_0000);
    r.subframe_hi_in(sfR);
    r.bmc_lo_in(bmcLoR);
    r.rx_pcm_in(cfg.rx ? { 7'b0, pack(parOkR), rxPcmR } : 0);
    r.sts_in({ 16'b0, frmCntR, 6'b0, pack(parOkR), pack(lockR) });
  endrule

  rule step_spdif;
    if (txP[0]) begin
      txP[0] <= False;
      Bit#(32) v = txV[0];
      Bit#(24) pcm = v[23:0];
      Bit#(3)  f3  = v[26:24];
      Bit#(1)  p   = ^({ f3, pcm });
      Bit#(4)  pTok = (frmCntR == 0) ? 4'hB : 4'hE;
      Bit#(32) sf = { p, f3, pcm, pTok };
      Bit#(32) bLo = bmcEncode16(sf[15:0]);
      Bit#(32) bHi = bmcEncode16(sf[31:16]);
      sfR    <= sf;
      bmcLoR <= bLo;
      if (cfg.rx && r.ctrl[1] == 1'b1) begin
        Bit#(16) decLo = bmcDecode16(bLo);
        Bit#(16) decHi = bmcDecode16(bHi);
        Bit#(32) rxSf  = { decHi, decLo };
        rxPcmR <= rxSf[27:4];
        parOkR <= (^(rxSf[31:4]) == 1'b0);
        lockR  <= True;
      end
      frmCntR <= (frmCntR >= 8'd191) ? 0 : (frmCntR + 1);
      doneR   <= True;
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && a == 8'h04 && r.ctrl[0] == 1'b1) begin
        txP[1] <= True;
        txV[1] <= truncate(req.wdata);
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = doneR && (r.ctrl[2] == 1'b1);
endmodule

endpackage
