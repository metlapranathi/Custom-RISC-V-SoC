
`timescale 1ns/1ps

module tb_uart_start_strobe;

    reg clk;
    reg rst;

    reg [31:0] waddr;
    reg [31:0] wdata;
    reg wen;
    reg [3:0] wstrb;

    reg [31:0] raddr;
    reg ren;

    wire wready;
    wire [31:0] rdata;
    wire rvalid;
    wire uart_tx;

    integer errors;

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

    always #5 clk = ~clk;

    initial begin
        clk = 0;
        rst = 1;

        waddr = 0;
        wdata = 0;
        wen = 0;
        wstrb = 0;

        raddr = 0;
        ren = 0;

        errors = 0;

        $display("--------------------------------------");
        $display("UART START strobe corner-case test");
        $display("--------------------------------------");

        // Apply reset.
        repeat (3) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);

        // Check: The UART register interface is always write-ready.
        if (wready === 1'b1)
        $display("PASS: UART write-ready is asserted");
        else begin
        $display("FAIL: UART write-ready is not asserted");
        errors = errors + 1;
        end

        // Test 1: START must be low after reset.
        if (dut.csr_u_ctrl_start_out === 1'b0)
            $display("PASS: START is low after reset");
        else begin
            $display("FAIL: START is not low after reset");
            errors = errors + 1;
        end

        // Test 2: A valid START write must assert the START pulse.
        @(negedge clk);
        waddr = 32'h00000008;
        wdata = 32'h00000200;
        wstrb = 4'b0010;
        wen = 1'b1;

        @(posedge clk);
        #1;

        if (dut.csr_u_ctrl_start_out === 1'b1)
            $display("PASS: Valid START write asserts START");
        else begin
            $display("FAIL: Valid START write did not assert START");
            errors = errors + 1;
        end

        // Test 3: Removing the write must deassert the one-cycle pulse.
        @(negedge clk);
        wen = 1'b0;
        wstrb = 4'b0000;
        waddr = 32'h00000000;
        wdata = 32'h00000000;

        @(posedge clk);
        #1;

        if (dut.csr_u_ctrl_start_out === 1'b0)
            $display("PASS: START deasserts after the write pulse");
        else begin
            $display("FAIL: START did not deassert after the write pulse");
            errors = errors + 1;
        end

        // Test 4: Attempt START = 1 with byte lane 1 disabled.
        // The data still contains bit 9 = 1, so this tests the strobe.
        @(negedge clk);
        waddr = 32'h00000008;
        wdata = 32'h00000200;
        wstrb = 4'b0001;
        wen = 1'b1;

        @(posedge clk);
        #1;

        if (dut.csr_u_ctrl_start_out === 1'b0)
            $display("PASS: Disabled byte lane prevents START assertion");
        else begin
            $display("FAIL: START asserted with byte lane 1 disabled");
            errors = errors + 1;
        end

        // End the bus transaction.
        @(negedge clk);
        wen = 1'b0;
        wstrb = 4'b0000;
        waddr = 32'h00000000;
        wdata = 32'h00000000;

        // Test 5: Writing START data to the wrong register
// address must not assert START.
@(negedge clk);
waddr = 32'h00000004;
wdata = 32'h00000200;
wstrb = 4'b0010;
wen = 1'b1;

@(posedge clk);
#1;

if (dut.csr_u_ctrl_start_out === 1'b0)
    $display("PASS: Wrong register address does not assert START");
else begin
    $display("FAIL: Wrong register address asserted START");
    errors = errors + 1;
end

// End the bus transaction.
@(negedge clk);
wen = 1'b0;
wstrb = 4'b0000;
waddr = 0;
wdata = 0;

// Test 6: Writing zero to START must not assert the pulse.
@(negedge clk);
waddr = 32'h00000008;
wdata = 32'h00000000;
wstrb = 4'b0010;
wen = 1'b1;

@(posedge clk);
#1;

if (dut.csr_u_ctrl_start_out === 1'b0)
    $display("PASS: Writing START = 0 keeps START deasserted");
else begin
    $display("FAIL: Writing START = 0 asserted START");
    errors = errors + 1;
end

// End the bus transaction.
@(negedge clk);
wen = 1'b0;
wstrb = 4'b0000;
waddr = 0;
wdata = 0;

        repeat (2) @(negedge clk);

        $display("--------------------------------------");
        $display("START strobe errors: %0d", errors);
        $display("--------------------------------------");

        if (errors == 0) begin
            $display("PASS: START strobe verification successful");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: START strobe test found %0d error(s)",
                   errors);
        end
    end

    // Timeout protection.
    initial begin
        #100000;
        $fatal(1, "FAIL: START strobe testbench timeout");
    end

endmodule
