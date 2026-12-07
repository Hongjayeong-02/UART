// G2 debug monitor (included at the end of g2_v3_inst.vh)
`ifdef G2_DBG
  always @(posedge PCLK) begin
    if (v3_psel)
      $display("%t V3APB psel=%b en=%b wr=%b a=%h wd=%h rd=%h rdy=%b err=%b pclken=%b",
               $time, v3_psel, exp_penable, exp_pwrite, exp_paddr, exp_pwdata,
               v3_prdata, v3_pready, v3_pslverr, PCLKEN);
    if (u_uart_v3.u_uart_apb.r_txPush)
      $display("%t V3 TXPUSH data=%h", $time, u_uart_v3.u_uart_apb.r_txPushData);
    if (u_uart_v3.u_uart_apb.w_rxRdEn)
      $display("%t V3 RXPOP", $time);
  end
`endif
