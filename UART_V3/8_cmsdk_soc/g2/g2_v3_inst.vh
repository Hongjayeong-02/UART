// ---------------------------------------------------------------
// G2 : UART V3 (cmsdk_uart_v3_wrapper) on CMSDK APB expansion port 12
//      0x4000_C000 - 0x4000_CFFF, IRQ -> intisr_cm0[16]
// included in cmsdk_mcu_system.v (G2 copy only)
// ---------------------------------------------------------------
  wire          v3_psel;
  wire [31:0]   v3_prdata;
  wire          v3_pready;
  wire          v3_pslverr;
  wire          v3_irq;
  wire          v3_txd;
  wire [14:0]   v3_zero15 = 15'd0;   // pads v3_irq onto intisr_cm0[16]

  // wrapper decodes PADDR[15:12] == 4 as its own slot (G1 contract);
  // the APB mux already selected slot 12, so present it as the local slot.
  cmsdk_uart_v3_wrapper #(.STRICT_APB_ERR(1'b1)) u_uart_v3 (
    .i_pclk     (PCLK),               // free-running: baud counter must not stop
    .i_presetn  (PRESETn),
    .i_psel     (v3_psel),
    .i_penable  (exp_penable),
    .i_pwrite   (exp_pwrite),
    .i_paddr    ({4'h4, exp_paddr[11:0]}),
    .i_pwdata   (exp_pwdata),
    .o_prdata   (v3_prdata),
    .o_pready   (v3_pready),
    .o_pslverr  (v3_pslverr),
    .i_uartRx   (1'b1),               // internal loopback is used
    .o_uartTx   (v3_txd),
    .o_irq      (v3_irq)
  );
`include "g2_dbg.vh"
