`timescale 1ns/1ps

module tb_cmsdk_uart_v3_wrapper;


localparam UART0_TXDATA  = 16'h4000;
localparam UART0_RXDATA  = 16'h4004;
localparam UART0_STATUS  = 16'h4008;
localparam UART0_CTRL    = 16'h400C;
localparam UART0_BAUDDIV = 16'h4010;

localparam CTRL_LOOPBACK_8N1 = 32'h0000_0087;
localparam BAUD_DIV_FAST     = 32'd8;


reg             r_pclk;
reg             r_presetn;
reg             r_psel;
reg             r_penable;
reg             r_pwrite;
reg     [15:0]  r_paddr;
reg     [31:0]  r_pwdata;
reg             r_uartRx;

wire    [31:0]  w_prdata;
wire            w_pready;
wire            w_pslverr;
wire            w_uartTx;
wire            w_irq;

integer         r_errorCnt;
integer         r_waitCnt;
integer         r_pollCnt;
reg     [31:0]  r_readData;
reg             r_readErr;


cmsdk_uart_v3_wrapper #(
        .STRICT_APB_ERR (1'b1)
) uut (
        .i_pclk         (r_pclk),
        .i_presetn      (r_presetn),

        .i_psel         (r_psel),
        .i_penable      (r_penable),
        .i_pwrite       (r_pwrite),
        .i_paddr        (r_paddr),
        .i_pwdata       (r_pwdata),

        .o_prdata       (w_prdata),
        .o_pready       (w_pready),
        .o_pslverr      (w_pslverr),

        .i_uartRx       (r_uartRx),
        .o_uartTx       (w_uartTx),
        .o_irq          (w_irq)
);


always #10 r_pclk = ~r_pclk;   // 50 MHz PCLK


task apb_idle;
        begin
                r_psel    = 1'b0;
                r_penable = 1'b0;
                r_pwrite  = 1'b0;
                r_paddr   = 16'd0;
                r_pwdata  = 32'd0;
        end
endtask


task reset_dut;
        begin
                r_presetn = 1'b0;
                apb_idle();
                r_uartRx = 1'b1;

                repeat (5)
                        @(posedge r_pclk);

                @(negedge r_pclk);
                r_presetn = 1'b1;

                // uart_apb contains a 2-FF reset-release synchronizer.
                repeat (4)
                        @(posedge r_pclk);
        end
endtask


task apb_write;
        input   [15:0]  addr;
        input   [31:0]  data;
        output  integer wait_count;
        output          err;

        begin
                wait_count = 0;

                // SETUP phase
                @(negedge r_pclk);
                r_psel    = 1'b1;
                r_penable = 1'b0;
                r_pwrite  = 1'b1;
                r_paddr   = addr;
                r_pwdata  = data;

                // ACCESS phase: sample PREADY/PSLVERR in the middle of the
                // cycle, i.e. BEFORE the edge that completes the transfer.
                @(negedge r_pclk);
                r_penable = 1'b1;
                #1;
                while (w_pready !== 1'b1) begin
                        wait_count = wait_count + 1;
                        @(negedge r_pclk);
                        #1;
                end
                err = w_pslverr;

                // Transfer completes on this edge.
                @(posedge r_pclk);
                @(negedge r_pclk);
                apb_idle();
        end
endtask


task apb_read;
        input   [15:0]  addr;
        output  [31:0]  data;
        output  integer wait_count;
        output          err;

        begin
                wait_count = 0;

                @(negedge r_pclk);
                r_psel    = 1'b1;
                r_penable = 1'b0;
                r_pwrite  = 1'b0;
                r_paddr   = addr;
                r_pwdata  = 32'd0;

                @(negedge r_pclk);
                r_penable = 1'b1;
                #1;
                while (w_pready !== 1'b1) begin
                        wait_count = wait_count + 1;
                        @(negedge r_pclk);
                        #1;
                end
                // PRDATA is valid together with PREADY=1, before the edge.
                data = w_prdata;
                err  = w_pslverr;

                @(posedge r_pclk);
                @(negedge r_pclk);
                apb_idle();
        end
endtask


task check_no_error;
        input [255:0] name;
        input         err;

        begin
                if (err !== 1'b0) begin
                        $display("FAIL: %0s unexpected PSLVERR", name);
                        r_errorCnt = r_errorCnt + 1;
                end else begin
                        $display("PASS: %0s", name);
                end
        end
endtask


initial begin
        r_pclk     = 1'b0;
        r_presetn  = 1'b0;
        r_errorCnt = 0;
        r_readData = 32'd0;
        r_readErr  = 1'b0;
        r_waitCnt  = 0;
        r_pollCnt  = 0;

        reset_dut();

        // -------------------------------------------------
        // INIT: program BAUDDIV while the UART is still disabled.
        // V3 uart_baud_gen compares r_clkCnt == i_baudDiv. Lowering
        // BAUDDIV after enable (count already > new div) makes the
        // counter wrap through 2^16 (~65k cycles) before the first tick.
        // -------------------------------------------------
        apb_write(UART0_BAUDDIV, BAUD_DIV_FAST,
                  r_waitCnt, r_readErr);
        check_no_error("BAUDDIV write (before enable)", r_readErr);

        // -------------------------------------------------
        // TEST 1: CMSDK UART0 address translation
        // 0x4000_400C -> internal UART offset 0x0C.
        // -------------------------------------------------
        apb_write(UART0_CTRL, CTRL_LOOPBACK_8N1,
                  r_waitCnt, r_readErr);
        check_no_error("UART0 CTRL write", r_readErr);

        apb_read(UART0_CTRL, r_readData,
                 r_waitCnt, r_readErr);

        if ((r_readErr !== 1'b0) ||
            (r_waitCnt != 0) ||
            (r_readData[7:0] !== CTRL_LOOPBACK_8N1[7:0])) begin
                $display("FAIL: address translation data=%08h wait=%0d err=%b",
                         r_readData, r_waitCnt, r_readErr);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                $display("PASS: address translation 0x400C -> 0x0C");
        end

        // -------------------------------------------------
        // TEST 2: Out-of-slot access terminates immediately.
        // -------------------------------------------------
        apb_read(16'h5000, r_readData,
                 r_waitCnt, r_readErr);

        if ((r_waitCnt != 0) ||
            (r_readErr !== 1'b1) ||
            (r_readData !== 32'd0)) begin
                $display("FAIL: out-of-slot data=%08h wait=%0d err=%b",
                         r_readData, r_waitCnt, r_readErr);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                $display("PASS: out-of-slot PREADY=1 PSLVERR=1 PRDATA=0");
        end

        // -------------------------------------------------
        // TEST 2b: Out-of-slot WRITE must not reach the UART.
        // (TEST 2 alone cannot detect a missing PSEL gate, because the
        //  wrapper output mux hides the UART response.)
        // -------------------------------------------------
        apb_write(16'h500C, 32'h0000_0000,
                  r_waitCnt, r_readErr);

        if ((r_waitCnt != 0) || (r_readErr !== 1'b1)) begin
                $display("FAIL: out-of-slot write wait=%0d err=%b",
                         r_waitCnt, r_readErr);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                $display("PASS: out-of-slot write PREADY=1 PSLVERR=1");
        end

        apb_read(UART0_CTRL, r_readData,
                 r_waitCnt, r_readErr);

        if (r_readData[7:0] !== CTRL_LOOPBACK_8N1[7:0]) begin
                $display("FAIL: out-of-slot write leaked into UART CTRL=%02h",
                         r_readData[7:0]);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                $display("PASS: out-of-slot write did not modify UART CTRL");
        end

        // -------------------------------------------------
        // TEST 2c: In-slot unmapped offset with STRICT_APB_ERR=1.
        // Expected value must match the uart_apb STRICT_APB_ERR spec.
        // -------------------------------------------------
        apb_read(16'h4020, r_readData,
                 r_waitCnt, r_readErr);

        if ((r_waitCnt != 0) || (r_readErr !== 1'b1)) begin
                $display("FAIL: in-slot unmapped 0x4020 wait=%0d err=%b",
                         r_waitCnt, r_readErr);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                $display("PASS: in-slot unmapped 0x4020 PSLVERR=1 (STRICT)");
        end

        // -------------------------------------------------
        // TEST 3: RXDATA read inserts exactly one wait cycle.
        // Fill RX FIFO through the IP's internal loopback first.
        // -------------------------------------------------
        apb_read(UART0_BAUDDIV, r_readData,
                 r_waitCnt, r_readErr);

        if ((r_readErr !== 1'b0) || (r_readData[15:0] !== BAUD_DIV_FAST[15:0])) begin
                $display("FAIL: BAUDDIV readback=%04h err=%b",
                         r_readData[15:0], r_readErr);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                $display("PASS: BAUDDIV readback=%0d", r_readData[15:0]);
        end

        apb_write(UART0_TXDATA, 32'h0000_00A5,
                  r_waitCnt, r_readErr);
        check_no_error("TXDATA write", r_readErr);

        // STATUS[2] = w_rxFifoEmpty (uart_apb.v, ADDR_STATUS)
        r_pollCnt = 0;
        r_readData = 32'h0000_0004;     // assume empty until first read

        while ((r_readData[2] !== 1'b0) &&
               (r_pollCnt < 5000)) begin
                apb_read(UART0_STATUS, r_readData,
                         r_waitCnt, r_readErr);
                r_pollCnt = r_pollCnt + 1;
        end

        if (r_readData[2] !== 1'b0) begin
                $display("FAIL: loopback RX timeout STATUS=%08h", r_readData);
                r_errorCnt = r_errorCnt + 1;
        end else begin
                apb_read(UART0_RXDATA, r_readData,
                         r_waitCnt, r_readErr);

                if ((r_readErr !== 1'b0) ||
                    (r_waitCnt != 1) ||
                    (r_readData[7:0] !== 8'hA5)) begin
                        $display("FAIL: RXDATA data=%02h wait=%0d err=%b",
                                 r_readData[7:0], r_waitCnt, r_readErr);
                        r_errorCnt = r_errorCnt + 1;
                end else begin
                        $display("PASS: RXDATA=A5 exact wait=1 cycle");
                end
        end

        if (r_errorCnt == 0) begin
                $display("========================================");
                $display("CMSDK UART V3 G1 WRAPPER ALL PASS");
                $display("========================================");
        end else begin
                $display("========================================");
                $display("CMSDK UART V3 G1 WRAPPER FAIL: %0d", r_errorCnt);
                $display("========================================");
        end

        $finish;
end


initial begin
        #5000000;
        $display("FAIL: global timeout");
        $finish;
end


endmodule
