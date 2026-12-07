`timescale 1ns/1ps

module cmsdk_uart_v3_wrapper #(
        parameter STRICT_APB_ERR = 1'b1
)(
        input   wire            i_pclk,
        input   wire            i_presetn,

        input   wire            i_psel,
        input   wire            i_penable,
        input   wire            i_pwrite,
        input   wire    [15:0]  i_paddr,
        input   wire    [31:0]  i_pwdata,

        output  reg     [31:0]  o_prdata,
        output  reg             o_pready,
        output  reg             o_pslverr,

        input   wire            i_uartRx,
        output  wire            o_uartTx,
        output  wire            o_irq
);


// CMSDK APB slot 4: 0x4000_4000 - 0x4000_4FFF.
// The upstream CMSDK APB mux normally asserts PSEL4 only for this slot.
// Keep the local decode here as an integration guard and as a unit-testable
// contract for an incorrectly routed transaction.
wire            w_uart0Hit;
wire            w_uartPsel;
wire    [31:0]  w_uartPrdata;
wire            w_uartPready;
wire            w_uartPslverr;

assign w_uart0Hit = (i_paddr[15:12] == 4'h4);
assign w_uartPsel = i_psel && w_uart0Hit;


uart_apb #(
        .STRICT_APB_ERR (STRICT_APB_ERR)
) u_uart_apb (
        .clk            (i_pclk),
        .rst_n          (i_presetn),

        .i_psel         (w_uartPsel),
        .i_penable      (i_penable),
        .i_pwrite       (i_pwrite),
        .i_paddr        (i_paddr[7:0]),
        .i_pwdata       (i_pwdata),

        .o_prdata       (w_uartPrdata),
        .o_pready       (w_uartPready),
        .o_pslverr      (w_uartPslverr),

        .i_uartRx       (i_uartRx),
        .o_uartTx       (o_uartTx),
        .o_irq          (o_irq)
);


// Out-of-slot policy for G1:
//   - never stall the APB bus
//   - return zero data
//   - flag PSLVERR only in the ACCESS phase
always @(*) begin
        o_prdata  = 32'd0;
        o_pready  = 1'b1;
        o_pslverr = 1'b0;

        if (i_psel) begin
                if (w_uart0Hit) begin
                        o_prdata  = w_uartPrdata;
                        o_pready  = w_uartPready;
                        o_pslverr = w_uartPslverr;
                end else begin
                        o_prdata  = 32'd0;
                        o_pready  = 1'b1;
                        o_pslverr = i_penable;
                end
        end
end


endmodule
