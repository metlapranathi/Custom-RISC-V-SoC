
`timescale 1ns/1ps

module tb_uart_tx_done;

    reg clk;
    reg rst;

    reg [31:0] waddr;
    reg [31:0] wdata;
    reg wen;
    reg [3:0] wstrb;

    wire wready;

    reg [31:0] raddr;
    reg ren;
    wire [31:0] rdata;
    wire rvalid;

    wire uart_tx;

    integer errors;
    reg [31:0] status_value;

    uart_ip dut (
        .clk(clk),
        .rst(rst),

        .waddr(waddr),
        .wdata(wdata),
        .wen(wen),
        .wstrb(wstrb),
        .wready(wready),

        .raddr(raddr),
        .ren(ren),
        .rdata(rdata),
        .rvalid(rvalid),

        .o_uart_tx(uart_tx)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Check the internal TX_DONE state.
    task check_tx_done;
        input expected;
        input [511:0] test_name;
        begin
            if (dut.uart_regs_interface_u0.csr_u_stat_tx_done_ff
                !== expected) begin

                $display("FAIL: %0s", test_name);
                $display("      Expected=%b, Actual=%b",
                         expected,
                         dut.uart_regs_interface_u0.csr_u_stat_tx_done_ff);
                errors = errors + 1;
            end
            else begin
                $display("PASS: %0s", test_name);
            end
        end
    endtask

    // Read U_STAT through the external register interface.
    // Also verify rvalid assertion and deassertion.
    task read_status;
        output [31:0] value;
        begin
            @(negedge clk);
            raddr = 32'h00000004;
            ren = 1'b1;

            @(posedge clk);
            #1;

            if (rvalid !== 1'b1) begin
                $display("FAIL: U_STAT rvalid was not asserted");
                errors = errors + 1;
            end
            else begin
                $display("PASS: U_STAT rvalid asserted");
            end

            value = rdata;

            $display("INFO: U_STAT read data = 0x%08h", value);

            @(negedge clk);
            ren = 1'b0;
            raddr = 32'h00000000;

            @(posedge clk);
            #1;

            if (rvalid !== 1'b0) begin
                $display("FAIL: U_STAT rvalid did not deassert");
                errors = errors + 1;
            end
            else begin
                $display("PASS: U_STAT rvalid deasserted");
            end
        end
    endtask

    // Check the externally visible TX_DONE status bit.
    task check_status_bit;
        input [31:0] value;
        input expected;
        input [511:0] test_name;
        begin
            if (value[13] !== expected) begin
                $display("FAIL: %0s", test_name);
                $display("      Expected TX_DONE=%b, Actual TX_DONE=%b",
                         expected, value[13]);
                errors = errors + 1;
            end
            else begin
                $display("PASS: %0s", test_name);
            end
        end
    endtask

    initial begin
        errors = 0;

        rst = 1'b1;

        waddr = 0;
        wdata = 0;
        wen = 0;
        wstrb = 0;

        raddr = 0;
        ren = 0;

        status_value = 0;

        $display("--------------------------------------");
        $display("UART TX_DONE status verification");
        $display("--------------------------------------");

        // Apply reset.
        repeat (3) @(negedge clk);
        rst = 1'b0;

        @(negedge clk);

        if (wready !== 1'b1) begin
            $display("FAIL: UART write-ready is not asserted");
            errors = errors + 1;
        end
        else begin
            $display("PASS: UART write-ready is asserted");
        end

        check_tx_done(1'b0, "TX_DONE is zero after reset");

        // -------------------------------------------------
        // TEST 1: Completion event sets TX_DONE.
        // -------------------------------------------------

        force dut.uart_regs_interface_u0.csr_u_stat_tx_done_in = 1'b1;

        @(posedge clk);
        #1;

        check_tx_done(1'b1, "Completion event sets TX_DONE");

        // Remove the completion event.
        @(negedge clk);
        release dut.uart_regs_interface_u0.csr_u_stat_tx_done_in;

        @(posedge clk);
        #1;

        check_tx_done(1'b1, "TX_DONE remains set after event pulse");

        // -------------------------------------------------
        // TEST 2: U_STAT read returns TX_DONE = 1.
        // The same read clears the internal status bit.
        // -------------------------------------------------

        read_status(status_value);

        check_status_bit(
            status_value,
            1'b1,
            "U_STAT read returns TX_DONE = 1"
        );

        check_tx_done(
            1'b0,
            "U_STAT read clears internal TX_DONE"
        );

        // -------------------------------------------------
        // TEST 3: Completion event and U_STAT read
        // occur on the same clock edge.
        // -------------------------------------------------

        @(negedge clk);

        raddr = 32'h00000004;
        ren = 1'b1;

        force dut.uart_regs_interface_u0.csr_u_stat_tx_done_in = 1'b1;

        @(posedge clk);
        #1;

        if (rvalid !== 1'b1) begin
            $display("FAIL: Simultaneous read did not assert rvalid");
            errors = errors + 1;
        end
        else begin
            $display("PASS: Simultaneous read asserted rvalid");
        end

        // The read captures the previous TX_DONE value (zero).
        check_status_bit(
            rdata,
            1'b0,
            "Simultaneous read returns previous TX_DONE value"
        );

        // Completion event has priority over clear-on-read.
        check_tx_done(
            1'b1,
            "Completion event wins over simultaneous read clear"
        );

        // End the read and release the forced event.
        @(negedge clk);

        ren = 1'b0;
        raddr = 0;

        release dut.uart_regs_interface_u0.csr_u_stat_tx_done_in;

        @(posedge clk);
        #1;

        if (rvalid !== 1'b0) begin
            $display("FAIL: rvalid did not deassert after simultaneous read");
            errors = errors + 1;
        end
        else begin
            $display("PASS: rvalid deasserted after simultaneous read");
        end

        // -------------------------------------------------
        // TEST 4: The completion event remains sticky.
        // A subsequent U_STAT read must return TX_DONE = 1.
        // -------------------------------------------------

        check_tx_done(
            1'b1,
            "TX_DONE remains set after simultaneous event and read"
        );

        read_status(status_value);

        check_status_bit(
            status_value,
            1'b1,
            "Subsequent U_STAT read returns TX_DONE = 1"
        );

        check_tx_done(
            1'b0,
            "Subsequent U_STAT read clears TX_DONE"
        );

        // -------------------------------------------------
        // TEST 5: A further read returns TX_DONE = 0.
        // -------------------------------------------------

        read_status(status_value);

        check_status_bit(
            status_value,
            1'b0,
            "U_STAT read after clear returns TX_DONE = 0"
        );

        check_tx_done(
            1'b0,
            "TX_DONE remains clear after subsequent read"
        );

        // -------------------------------------------------
        // FINAL RESULT
        // -------------------------------------------------

        $display("--------------------------------------");
        $display("TX_DONE verification errors: %0d", errors);
        $display("--------------------------------------");

        if (errors == 0) begin
            $display("PASS: All TX_DONE tests completed successfully");
            $finish;
        end
        else begin
            $fatal(1,
                   "FAIL: TX_DONE test found %0d error(s)",
                   errors);
        end
    end

    // Timeout protection.
    initial begin
        #100000;
        $fatal(1, "FAIL: TX_DONE testbench timeout");
    end

endmodule
