`timescale 1ns/1ps
// tb_uart_v4_rand : UART V4 random regression (SystemVerilog, class-free)
//
//   Each iteration draws a random configuration (BAUDDIV, parity, stop bits,
//   data bits) and a random set of operations :
//     TX  : random bytes through TXDATA, the line monitor decodes o_uartTx with
//           the same configuration and the scoreboard compares bytes, parity
//           and stop bits
//     RX  : a line driver (BFM) sends random bytes on i_uartRx, some with an
//           injected parity or frame error ; RXDATA entries and the sticky
//           IRQ_STATUS bits are compared with the injected frames
//     OVF : 18 bytes without reading -> RX overflow sticky, first 16 kept
//     CFG : CTRL / BAUDDIV written again while CFG_BUSY -> PSLVERR, value kept
//   PCLK and UART_CLK are asynchronous (10 ns / 20.833 ns).
//
//   Checks   : scoreboard (data path), SVA (APB protocol, IRQ, X), CFG refusal
//   Coverage : covergroups on configuration x operation, RX error kind,
//              APB access / response, FIFO corner cases (Xcelium -coverage)
//
//   Why class-free : the lab Xcelium license runs SV RTL + SVA but refuses any
//   snapshot with a class or a queue (NOLICN). Random items are packed structs,
//   drawn with $urandom_range (weighted like the original constraints :
//   err 70/15/15, overflow 20 %, cfg-busy 40 %), queues are fixed ring buffers.
//
//   plusargs : +ITER=<n> (default 40)  seed : xrun -svseed <n>
//   defines  : NO_COVER (covergroups off), NO_SVA (concurrent assertions -> same
//              rules as clocked procedural checks). Counter-based coverage (FCOV)
//              is always on.
//   ends with "ALL PASS" or "FAIL" lines ; errors are counted, not fatal

// check : counted, first 30 failures printed. MSG is a parenthesized $display list
`define CHK(C, MSG) begin nChk++; if (!(C)) begin nErr++; if (nErr <= 30) $display MSG; end end
// protocol rule checked every PCLK : errors counted, cycles counted apart (nProt)
`define CHKP(C, MSG) begin if (!(C)) begin nErr++; if (nErr <= 30) $display MSG; end end

module tb_uart_v4_rand;

// ---------------------------------------------------------------
// clocks / reset / DUT
// ---------------------------------------------------------------
localparam real PCLK_HALF = 5.0;
localparam real UCLK_HALF = 10.4165;            // 48 MHz, asynchronous to PCLK

logic           pclk = 0, uclk = 0, rst_n = 0;
always #(PCLK_HALF) pclk = ~pclk;
always #(UCLK_HALF) uclk = ~uclk;

logic           psel = 0, penable = 0, pwrite = 0;
logic   [7:0]   paddr = 0;
logic   [31:0]  pwdata = 0;
wire    [31:0]  prdata;
wire            pready, pslverr;
logic           rx_line = 1'b1;
wire            tx_line, irq;

uart_v4_apb #(.STRICT_APB_ERR(1'b0)) dut (
        .i_pclk(pclk), .i_uclk(uclk), .rst_n(rst_n),
        .i_psel(psel), .i_penable(penable), .i_pwrite(pwrite), .i_paddr(paddr),
        .i_pwdata(pwdata), .o_prdata(prdata), .o_pready(pready), .o_pslverr(pslverr),
        .i_uartRx(rx_line), .o_uartTx(tx_line), .o_irq(irq)
);

localparam [7:0] A_TXDATA = 8'h00, A_RXDATA = 8'h04, A_STATUS = 8'h08, A_CTRL = 8'h0C,
                 A_BAUDDIV = 8'h10, A_IRQ_EN = 8'h14, A_IRQ_STATUS = 8'h18, A_FIFO_LEVEL = 8'h1C;
localparam int   ST_TXFULL = 1, ST_RXEMPTY = 2, ST_RXFULL = 3, ST_TXBUSY = 4, ST_CFGBUSY = 9;
localparam int   RX_DEPTH = 16;

int nErr = 0, nChk = 0;
bit seenTxFull = 0, seenRxOvf = 0, seenRxFull = 0, seenIrq = 0;
// functional coverage counters (FCOV, see the coverage section)
int fc_fmt_tx [0:2][0:1][0:1];                          // par x stop2 x data7, TX frame seen on the line
int fc_fmt_rx [0:2][0:1][0:1];                          // par x stop2 x data7, RX run done
int fc_div    [1:3];
int fc_err    [0:2][0:2][0:1];                          // err x par x data7 (parity err x PAR_NONE ignored)
int fc_data   [0:2];                                    // zero / ones / mid
int fc_apb    [0:7][0:1];                               // register x read/write (legal ones only)
int fc_refuse [0:1];                                    // CTRL / BAUDDIV refused (PSLVERR)


// ---------------------------------------------------------------
// random items (packed structs + $urandom_range)
// ---------------------------------------------------------------
typedef enum bit [1:0] {PAR_NONE = 2'b00, PAR_EVEN = 2'b01, PAR_ODD = 2'b10} par_e;
typedef enum bit [1:0] {E_NONE = 2'd0, E_PARITY = 2'd1, E_FRAME = 2'd2} err_e;

typedef struct packed {
        bit [15:0] div;                                 // 1..3 : 1 bit = 16 * (div + 1) UART_CLK
        par_e      par;
        bit        stop2;
        bit        data7;
} cfg_t;

typedef struct packed {
        bit [7:0]  data;
        err_e      err;
} frame_t;

cfg_t cfg;

function automatic cfg_t rand_cfg();
        cfg_t c;
        c.div   = $urandom_range(1, 3);
        c.par   = par_e'($urandom_range(0, 2));
        c.stop2 = $urandom_range(0, 1);
        c.data7 = $urandom_range(0, 1);
        return c;
endfunction

function automatic frame_t rand_frame(par_e p, bit noErr);
        frame_t f; int r;
        r      = $urandom_range(0, 99);
        f.data = $urandom_range(0, 255);
        f.err  = noErr ? E_NONE : (r < 70) ? E_NONE : (r < 85) ? E_PARITY : E_FRAME;
        if (p == PAR_NONE && f.err == E_PARITY) f.err = E_NONE;   // no parity bit to corrupt
        return f;
endfunction

function automatic bit [31:0] ctrl_of(cfg_t c);         // EN | TXEN | RXEN | parity | stop2 | data7
        return {24'd0, 1'b0, c.data7, c.stop2, c.par, 3'b111};
endfunction
function automatic real bit_ns(cfg_t c);  return 16.0 * (c.div + 1) * 2.0 * UCLK_HALF; endfunction
function automatic bit [7:0] mask_of(cfg_t c); return c.data7 ? 8'h7F : 8'hFF; endfunction

function automatic bit par_bit(bit [7:0] d, bit data7, par_e p);
        bit x;
        x = data7 ? ^d[6:0] : ^d;
        return (p == PAR_ODD) ? ~x : x;                 // even : total ones even
endfunction

// ---------------------------------------------------------------
// APB master
// ---------------------------------------------------------------
// TB drives on the falling edge, the DUT samples on the rising edge : no race on
// any simulator. PREADY is a flop : once it is 1 the transfer ends at the next
// rising edge, so it is checked right after PENABLE is set and then every
// falling edge (read = one wait state).
task automatic apb_write(input [7:0] a, input [31:0] d, output bit err);
        @(negedge pclk); psel = 1; penable = 0; pwrite = 1; paddr = a; pwdata = d;
        @(negedge pclk); penable = 1;
        while (!pready) @(negedge pclk);
        err = pslverr;
        @(negedge pclk); psel = 0; penable = 0; pwrite = 0;
endtask

task automatic apb_read(input [7:0] a, output [31:0] d, output bit err);
        @(negedge pclk); psel = 1; penable = 0; pwrite = 0; paddr = a;
        @(negedge pclk); penable = 1;
        while (!pready) @(negedge pclk);
        d = prdata; err = pslverr;
        @(negedge pclk); psel = 0; penable = 0;
endtask

task automatic wr(input [7:0] a, input [31:0] d);
        bit e;
        apb_write(a, d, e);
        `CHK(!e, ("FAIL @%0t : write %02h = %08h : unexpected PSLVERR", $time, a, d))
endtask

task automatic rd(input [7:0] a, output [31:0] d);
        bit e;
        apb_read(a, d, e);
        `CHK(!e, ("FAIL @%0t : read %02h : unexpected PSLVERR", $time, a))
endtask

task automatic wait_cfg_idle();
        bit [31:0] s; int n;
        n = 0;
        do begin rd(A_STATUS, s); n++; end while (s[ST_CFGBUSY] && n < 500);
        `CHK(!s[ST_CFGBUSY], ("FAIL @%0t : CFG_BUSY did not clear", $time))
endtask

task automatic apply_cfg(cfg_t c);
        wait_cfg_idle(); wr(A_BAUDDIV, c.div);
        wait_cfg_idle(); wr(A_CTRL, ctrl_of(c));
        wait_cfg_idle();
        repeat (40) @(posedge uclk);                     // applied at the next idle frame boundary
endtask

// ---------------------------------------------------------------
// TX expected-byte FIFO (ring buffer) and line monitor -> scoreboard
// ---------------------------------------------------------------
bit [7:0] txExp [0:63];
int       txWp = 0, txRp = 0;                         // count = txWp - txRp
int       txSeen = 0;

function automatic void tx_push(bit [7:0] d); txExp[txWp % 64] = d; txWp++; endfunction

`ifndef NO_COVER
covergroup cg_txf with function sample(par_e p, bit stop2, bit data7);
        option.per_instance = 1;
        cp_par : coverpoint p; cp_stop2 : coverpoint stop2; cp_data7 : coverpoint data7;
        x_fmt  : cross cp_par, cp_stop2, cp_data7;             // 12 frame formats seen on TX
endgroup
cg_txf cov_txf = new();
`endif

initial begin : tx_monitor
        bit [7:0] d, e; bit pb, s1, s2; real b;
        wait (rst_n);
        forever begin
                @(negedge tx_line);
                b = bit_ns(cfg);
                #(b / 2.0);
                `CHK(tx_line == 1'b0, ("FAIL @%0t : TX start bit not low at mid-bit", $time))
                d = 0;
                for (int i = 0; i < (cfg.data7 ? 7 : 8); i++) begin #(b); d[i] = tx_line; end
                if (cfg.par != PAR_NONE) begin
                        #(b); pb = tx_line;
                        `CHK(pb == par_bit(d, cfg.data7, cfg.par),
                             ("FAIL @%0t : TX parity bit %0b for %02h (cfg %h)", $time, pb, d, cfg))
                end
                #(b); s1 = tx_line;
                `CHK(s1, ("FAIL @%0t : TX stop bit 1 low", $time))
                if (cfg.stop2) begin
                        #(b); s2 = tx_line;
                        `CHK(s2, ("FAIL @%0t : TX stop bit 2 low", $time))
                end
                if (txWp == txRp) begin
                        `CHK(0, ("FAIL @%0t : TX frame %02h with nothing expected", $time, d))
                end else begin
                        e = txExp[txRp % 64] & mask_of(cfg); txRp++;
                        `CHK(d == e, ("FAIL @%0t : TX data got %02h exp %02h (cfg %h)", $time, d, e, cfg))
                end
                txSeen++;
                fc_fmt_tx[cfg.par][cfg.stop2][cfg.data7]++;
`ifndef NO_COVER
                cov_txf.sample(cfg.par, cfg.stop2, cfg.data7);
`endif
        end
end

// ---------------------------------------------------------------
// RX line driver (BFM)
// ---------------------------------------------------------------
task automatic send_rx(frame_t f);
        real b; int nb; bit p;
        b  = bit_ns(cfg);
        nb = cfg.data7 ? 7 : 8;
        p  = par_bit(f.data, cfg.data7, cfg.par);
        rx_line = 0; #(b);
        for (int i = 0; i < nb; i++) begin rx_line = f.data[i]; #(b); end
        if (cfg.par != PAR_NONE) begin rx_line = (f.err == E_PARITY) ? ~p : p; #(b); end
        rx_line = (f.err == E_FRAME) ? 1'b0 : 1'b1; #(b);
        if (cfg.stop2) begin rx_line = 1'b1; #(b); end
        rx_line = 1'b1; #(b * ((f.err == E_FRAME) ? 3.0 : 1.0));   // idle gap (longer after a break)
endtask

// ---------------------------------------------------------------
// coverage
// ---------------------------------------------------------------
`ifndef NO_COVER
covergroup cg_cfg with function sample(bit [15:0] div, par_e p, bit stop2, bit data7, bit tx, bit rx);
        option.per_instance = 1;
        cp_div   : coverpoint div { bins d1 = {1}; bins d2 = {2}; bins d3 = {3}; }
        cp_par   : coverpoint p;
        cp_stop2 : coverpoint stop2;
        cp_data7 : coverpoint data7;
        cp_tx    : coverpoint tx { bins used = {1}; }
        cp_rx    : coverpoint rx { bins used = {1}; }
        x_frame  : cross cp_par, cp_stop2, cp_data7;            // 12 frame formats
        x_tx     : cross cp_par, cp_stop2, cp_data7, cp_tx;
        x_rx     : cross cp_par, cp_stop2, cp_data7, cp_rx;
endgroup

covergroup cg_rx with function sample(err_e e, par_e p, bit data7, bit [7:0] d);
        option.per_instance = 1;
        cp_err  : coverpoint e;
        cp_par  : coverpoint p;
        cp_d7   : coverpoint data7;
        cp_data : coverpoint d { bins zero = {0}; bins ones = {8'hFF, 8'h7F}; bins mid = {[1:8'h7E], [8'h80:8'hFE]}; }
        x_err   : cross cp_err, cp_par, cp_d7 {
                ignore_bins no_par_bit = binsof(cp_err) intersect {E_PARITY} && binsof(cp_par) intersect {PAR_NONE};
        }
endgroup

covergroup cg_apb @(posedge pclk iff (psel && penable && pready));
        option.per_instance = 1;
        cp_addr : coverpoint paddr { bins regs[] = {A_TXDATA, A_RXDATA, A_STATUS, A_CTRL,
                                                     A_BAUDDIV, A_IRQ_EN, A_IRQ_STATUS, A_FIFO_LEVEL}; }
        cp_dir  : coverpoint pwrite;
        cp_err  : coverpoint pslverr;
        x_acc   : cross cp_addr, cp_dir {
                ignore_bins ro_write = binsof(cp_addr) intersect {A_RXDATA, A_STATUS, A_FIFO_LEVEL} && binsof(cp_dir) intersect {1};
                ignore_bins wo_read  = binsof(cp_addr) intersect {A_TXDATA} && binsof(cp_dir) intersect {0};
        }
        x_refuse : cross cp_addr, cp_err {          // PSLVERR only from a refused CTRL / BAUDDIV write
                bins ctrl_refused = binsof(cp_addr) intersect {A_CTRL}    && binsof(cp_err) intersect {1};
                bins div_refused  = binsof(cp_addr) intersect {A_BAUDDIV} && binsof(cp_err) intersect {1};
                ignore_bins others = binsof(cp_addr) intersect {A_TXDATA, A_RXDATA, A_STATUS, A_IRQ_EN, A_IRQ_STATUS, A_FIFO_LEVEL};
                ignore_bins ok     = binsof(cp_err) intersect {0};
        }
endgroup

covergroup cg_corner with function sample(bit txFull, bit rxOvf, bit rxFull, bit irqSeen);
        option.per_instance = 1;
        cp_txFull : coverpoint txFull  { bins hit = {1}; }
        cp_rxOvf  : coverpoint rxOvf   { bins hit = {1}; }
        cp_rxFull : coverpoint rxFull  { bins hit = {1}; }
        cp_irq    : coverpoint irqSeen { bins hit = {1}; }
endgroup

cg_cfg    cov_cfg    = new();
cg_rx     cov_rx     = new();
cg_apb    cov_apb    = new();
cg_corner cov_corner = new();
`endif

// ---------------------------------------------------------------
// SVA
// ---------------------------------------------------------------
`ifndef NO_SVA
`ifdef VERILATOR
`define SVA_FAIL(n) $error("FAIL SVA %s", n);
`else
`define SVA_FAIL(n) begin nErr++; $display("FAIL SVA %s @%0t", n, $time); end
`endif
default clocking cb @(posedge pclk); endclocking
// APB3 slave rules
a_pready_in_access : assert property (disable iff (!rst_n) pready |-> psel && penable)
        else `SVA_FAIL("a_pready_in_access")
a_pslverr_w_ready  : assert property (disable iff (!rst_n) pslverr |-> pready)
        else `SVA_FAIL("a_pslverr_w_ready")
a_prdata_known     : assert property (disable iff (!rst_n) (pready && !pwrite) |-> !$isunknown(prdata))
        else `SVA_FAIL("a_prdata_known")
a_read_one_wait    : assert property (disable iff (!rst_n) (psel && penable && !pwrite && $rose(penable)) |-> !pready)
        else `SVA_FAIL("a_read_one_wait")
// IRQ output = OR of enabled sticky / level status bits
a_irq_func         : assert property (disable iff (!rst_n) irq == |(dut.w_irqStatus & dut.r_irqEn))
        else `SVA_FAIL("a_irq_func")
// no X on outputs after reset
a_out_known        : assert property (disable iff (!rst_n) !$isunknown({tx_line, irq, pready, pslverr}))
        else `SVA_FAIL("a_out_known")
// PSLVERR only on CTRL / BAUDDIV writes (refused while CFG_BUSY)
a_pslverr_cfg_only : assert property (disable iff (!rst_n) pslverr |-> pwrite && (paddr == A_CTRL || paddr == A_BAUDDIV))
        else `SVA_FAIL("a_pslverr_cfg_only")

c_cfg_refused      : cover property (pslverr && paddr == A_CTRL);
c_div_refused      : cover property (pslverr && paddr == A_BAUDDIV);
c_irq_rise         : cover property ($rose(irq));
`else
// same 7 rules as clocked procedural checks (used where the simulator license
// refuses concurrent assertions) : sampled on the same posedge, previous-cycle
// values kept in r_* for $rose
int nProt = 0;
logic r_penable = 0;
always @(posedge pclk) begin
        if (rst_n) begin
                nProt++;
                `CHKP(!pready || (psel && penable), ("FAIL CHK a_pready_in_access @%0t", $time))
                `CHKP(!pslverr || pready,          ("FAIL CHK a_pslverr_w_ready @%0t", $time))
                `CHKP(!(pready && !pwrite) || !$isunknown(prdata), ("FAIL CHK a_prdata_known @%0t", $time))
                `CHKP(!(psel && penable && !pwrite && !r_penable) || !pready, ("FAIL CHK a_read_one_wait @%0t", $time))
                `CHKP(irq == |(dut.w_irqStatus & dut.r_irqEn), ("FAIL CHK a_irq_func @%0t", $time))
                `CHKP(!$isunknown({tx_line, irq, pready, pslverr}), ("FAIL CHK a_out_known @%0t", $time))
                `CHKP(!pslverr || (pwrite && (paddr == A_CTRL || paddr == A_BAUDDIV)), ("FAIL CHK a_pslverr_cfg_only @%0t", $time))
        end
        r_penable <= penable;
end
`endif

// ---------------------------------------------------------------
// functional coverage, counter based (always on, any simulator / license)
//   same bins as the covergroups ; printed as FCOV at the end
// ---------------------------------------------------------------
// (counters declared at the top : used by the TX monitor before this point)
function automatic void fc_rx_sample(err_e e, par_e p, bit d7, bit [7:0] d);
        fc_err[e][p][d7]++;
        fc_data[(d == 0) ? 0 : (d == 8'hFF || d == 8'h7F) ? 1 : 2]++;
endfunction

always @(posedge pclk) if (rst_n && psel && penable && pready) begin
        fc_apb[paddr[4:2]][pwrite]++;
        if (pslverr && paddr == A_CTRL)    fc_refuse[0]++;
        if (pslverr && paddr == A_BAUDDIV) fc_refuse[1]++;
end

function automatic void fc_report();
        int hit, tot;
        hit = 0; tot = 0;                                                    // TX formats 12
        for (int p = 0; p < 3; p++) for (int s = 0; s < 2; s++) for (int d = 0; d < 2; d++) begin tot++; if (fc_fmt_tx[p][s][d] > 0) hit++; end
        $display("FCOV tx_format   %0d / %0d", hit, tot);
        hit = 0; tot = 0;                                                    // RX formats 12
        for (int p = 0; p < 3; p++) for (int s = 0; s < 2; s++) for (int d = 0; d < 2; d++) begin tot++; if (fc_fmt_rx[p][s][d] > 0) hit++; end
        $display("FCOV rx_format   %0d / %0d", hit, tot);
        hit = 0; for (int i = 1; i <= 3; i++) if (fc_div[i] > 0) hit++;
        $display("FCOV bauddiv     %0d / 3", hit);
        hit = 0; tot = 0;                                                    // err x par x d7 : 18 - 2 = 16
        for (int e = 0; e < 3; e++) for (int p = 0; p < 3; p++) for (int d = 0; d < 2; d++)
                if (!(e == E_PARITY && p == PAR_NONE)) begin
                        tot++; if (fc_err[e][p][d] > 0) hit++;
                        else $display("FCOV   hole rx_err err=%0d par=%0d data7=%0d", e, p, d);
                end
        $display("FCOV rx_err      %0d / %0d", hit, tot);
        hit = 0; for (int i = 0; i < 3; i++) if (fc_data[i] > 0) hit++;
        $display("FCOV rx_data     %0d / 3", hit);
        hit = 0; tot = 0;                                                    // legal accesses : 13
        for (int a = 0; a < 8; a++) for (int w = 0; w < 2; w++) begin
                bit legal;
                legal = w ? !(a == 1 || a == 2 || a == 7) : (a != 0);      // RXDATA/STATUS/FIFO_LEVEL RO, TXDATA WO
                if (legal) begin
                        tot++; if (fc_apb[a][w] > 0) hit++;
                        else $display("FCOV   hole apb addr=%02h write=%0d", a * 4, w);
                end
        end
        $display("FCOV apb_access  %0d / %0d", hit, tot);
        hit = (fc_refuse[0] > 0) + (fc_refuse[1] > 0);
        $display("FCOV cfg_refused %0d / 2", hit);
        hit = seenTxFull + seenRxOvf + seenRxFull + seenIrq;
        $display("FCOV corner      %0d / 4", hit);
endfunction

// ---------------------------------------------------------------
// operations
// ---------------------------------------------------------------
always @(posedge pclk) if (rst_n && irq) seenIrq = 1;

task automatic do_tx(int n);
        bit [31:0] s; bit [7:0] d; int k;
        for (int i = 0; i < n; i++) begin
                k = 0;
                do begin rd(A_STATUS, s); k++; end while (s[ST_TXFULL] && k < 5000);
                if (s[ST_TXFULL]) begin `CHK(0, ("FAIL @%0t : TX FIFO stayed full", $time)) return; end
                d = $urandom_range(0, 255);
                tx_push(d);
                wr(A_TXDATA, d);
                if (i > 0 && i % 7 == 0) begin rd(A_STATUS, s); if (s[ST_TXFULL]) seenTxFull = 1; end
        end
endtask

task automatic burst_tx_full();                        // up to 18 back-to-back writes : FIFO full reached
        bit [31:0] s; bit [7:0] d; bit e;
        for (int i = 0; i < 18; i++) begin
                rd(A_STATUS, s);
                if (s[ST_TXFULL]) begin seenTxFull = 1; break; end
                d = $urandom_range(0, 255); tx_push(d); apb_write(A_TXDATA, d, e);
        end
endtask

task automatic wait_tx_done();
        bit [31:0] s; int k;
        k = 0;
        do begin rd(A_STATUS, s); k++; end while (s[ST_TXBUSY] && k < 200000);
        `CHK(!s[ST_TXBUSY], ("FAIL @%0t : TX did not finish", $time))
        #(bit_ns(cfg) * 2);
        `CHK(txWp == txRp, ("FAIL @%0t : %0d TX bytes never seen on the line", $time, txWp - txRp))
        txRp = txWp;                                    // resync after a failure
endtask

frame_t sent [0:31];                                    // frames of the current RX run

task automatic do_rx(int n, bit ovf);
        bit [31:0] d, st; bit [9:0] e; int nExp, total; bit expPar, expFrm;
        expPar = 0; expFrm = 0;
        total  = ovf ? RX_DEPTH + 2 : n;
        for (int i = 0; i < total; i++) begin
                sent[i] = rand_frame(cfg.par, ovf);
                send_rx(sent[i]);
                if (sent[i].err == E_PARITY) expPar = 1;
                if (sent[i].err == E_FRAME)  expFrm = 1;
                fc_rx_sample(sent[i].err, cfg.par, cfg.data7, sent[i].data & mask_of(cfg));
`ifndef NO_COVER
                cov_rx.sample(sent[i].err, cfg.par, cfg.data7, sent[i].data & mask_of(cfg));
`endif
        end
        repeat (10) @(posedge pclk);
        rd(A_IRQ_STATUS, st);
        `CHK(st[2] == expPar, ("FAIL @%0t : IRQ_STATUS parity sticky %0b exp %0b", $time, st[2], expPar))
        `CHK(st[3] == expFrm, ("FAIL @%0t : IRQ_STATUS frame sticky %0b exp %0b", $time, st[3], expFrm))
        `CHK(st[4] == ovf,    ("FAIL @%0t : IRQ_STATUS overflow sticky %0b exp %0b", $time, st[4], ovf))
        if (st[4]) seenRxOvf = 1;
        rd(A_STATUS, d); if (!d[ST_RXEMPTY] && d[ST_RXFULL]) seenRxFull = 1;
        nExp = ovf ? RX_DEPTH : total;
        for (int i = 0; i < nExp; i++) begin
                rd(A_RXDATA, d);
                e = {sent[i].err == E_FRAME, sent[i].err == E_PARITY, sent[i].data & mask_of(cfg)};
                `CHK(d[9:0] == e, ("FAIL @%0t : RX entry %0d got %03h exp %03h (cfg %h err %0d)",
                                    $time, i, d[9:0], e, cfg, sent[i].err))
        end
        rd(A_STATUS, d);
        `CHK(d[ST_RXEMPTY], ("FAIL @%0t : RX FIFO not empty after draining", $time))
        wr(A_IRQ_STATUS, 32'h1C);                       // W1C sticky bits
        rd(A_IRQ_STATUS, st);
        `CHK(st[4:2] == 3'b000, ("FAIL @%0t : sticky bits not cleared by W1C", $time))
endtask

task automatic do_cfg_busy();
        bit [31:0] v; bit e;
        wait_cfg_idle();
        wr(A_BAUDDIV, cfg.div);                         // accepted : CFG_BUSY -> 1
        apb_write(A_BAUDDIV, cfg.div + 1, e);           // refused
        `CHK(e, ("FAIL @%0t : BAUDDIV write while CFG_BUSY not refused", $time))
        wait_cfg_idle();
        rd(A_BAUDDIV, v);
        `CHK(v[15:0] == cfg.div, ("FAIL @%0t : refused BAUDDIV write changed value : %0d", $time, v[15:0]))
        wr(A_CTRL, ctrl_of(cfg));
        apb_write(A_CTRL, 32'h0, e);
        `CHK(e, ("FAIL @%0t : CTRL write while CFG_BUSY not refused", $time))
        wait_cfg_idle();
        rd(A_CTRL, v);
        `CHK(v[7:0] == (ctrl_of(cfg) & 8'h7F), ("FAIL @%0t : refused CTRL write changed value : %02h", $time, v[7:0]))
endtask

// ---------------------------------------------------------------
// main
// ---------------------------------------------------------------
initial begin
        int iters, nTx, nRx; bit doOvf, doCfgBusy; bit [31:0] v;
        if (!$value$plusargs("ITER=%d", iters)) iters = 40;
        repeat (5) @(posedge pclk); rst_n = 1;
        repeat (20) @(posedge pclk);
        wr(A_IRQ_EN, 32'h1F);
        for (int it = 0; it < iters; it++) begin
                cfg       = rand_cfg();
                nTx       = $urandom_range(0, 20);
                nRx       = $urandom_range(0, 12);
                doOvf     = ($urandom_range(0, 99) < 20);
                doCfgBusy = ($urandom_range(0, 99) < 40);
                apply_cfg(cfg);
                if (doCfgBusy) do_cfg_busy();
                if (nTx > 0) begin
                        if (it % 5 == 4) burst_tx_full(); else do_tx(nTx);
                        wait_tx_done();
                end
                if (nRx > 0 || doOvf) begin do_rx(nRx, doOvf); fc_fmt_rx[cfg.par][cfg.stop2][cfg.data7]++; end
                fc_div[cfg.div]++;
                rd(A_IRQ_EN, v);
                `CHK(v[4:0] == 5'h1F, ("FAIL @%0t : IRQ_EN read back %02h", $time, v[4:0]))
                rd(A_FIFO_LEVEL, v);
                `CHK(v == 0, ("FAIL @%0t : FIFO_LEVEL %08h with TX done and RX drained", $time, v))
`ifndef NO_COVER
                cov_cfg.sample(cfg.div, cfg.par, cfg.stop2, cfg.data7, nTx > 0, nRx > 0 || doOvf);
                cov_corner.sample(seenTxFull, seenRxOvf, seenRxFull, seenIrq);
`endif
                if (it % 10 == 9) $display("[%0t] iter %0d / %0d  checks=%0d errors=%0d tx=%0d",
                                           $time, it + 1, iters, nChk, nErr, txSeen);
        end
        $display("");
        $display("RESULT iters=%0d checks=%0d tx_frames=%0d errors=%0d", iters, nChk, txSeen, nErr);
`ifdef NO_SVA
        $display("PROTO 7 APB/IRQ/X rules checked on %0d PCLK cycles (procedural)", nProt);
`endif
        $display("CORNER txFull=%0b rxOvf=%0b rxFull=%0b irq=%0b", seenTxFull, seenRxOvf, seenRxFull, seenIrq);
`ifndef NO_COVER
        $display("COVER cfg=%0.1f rx=%0.1f apb=%0.1f corner=%0.1f txfmt=%0.1f (%%, this seed)",
                 cov_cfg.get_inst_coverage(), cov_rx.get_inst_coverage(), cov_apb.get_inst_coverage(),
                 cov_corner.get_inst_coverage(), cov_txf.get_inst_coverage());
`endif
        fc_report();
        if (nErr == 0) $display("ALL PASS tb_uart_v4_rand");
        else           $display("FAIL tb_uart_v4_rand : %0d errors", nErr);
        $finish;
end

initial begin #(200ms); $display("FAIL timeout"); $finish; end

endmodule
