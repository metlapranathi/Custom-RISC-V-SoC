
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

        repeat (3) @(negedge clk);
        rst = 0;

        repeat (2) @(negedge clk);

        // Test 1: START should initially be zero.
        if (dut.csr_u_ctrl_start_out === 1'b0)
            $display("PASS: START is low after reset");
        else begin
            $display("FAIL: START is not low after reset");
            errors = errors + 1;
        end

        // Test 2: Write START = 1 with byte lane 1 enabled.
        @(negedge clk);
        waddr = 32'h8;
        wdata = 32'h00000200;
        wstrb = 4'b0010;
        wen = 1;

        @(posedge clk);
        #1;

        if (dut.csr_u_ctrl_start_out === 1'b1)
            $display("PASS: Valid START write asserts START");
        else begin
            $display("FAIL: Valid START write did not assert START");
            errors = errors + 1;
        end

        // Test 3: Write U_CTRL with byte lane 1 disabled.
        // The START output should not remain asserted.
        @(negedge clk);
        waddr = 32'h8;
        wdata = 32'h00000000;
        wstrb = 4'b0001;
        wen = 1;

        @(posedge clk);
        #1;

        if (dut.csr_u_ctrl_start_out === 1'b0)
            $display("PASS: START cleared on disabled byte strobe");
        else begin
            $display("FAIL: START remained high on disabled byte strobe");
            errors = errors + 1;
        end

        // End bus write.
        @(negedge clk);
        wen = 0;
        wstrb = 0;
        waddr = 0;
        wdata = 0;

        repeat (3) @(negedge clk);

        $display("--------------------------------------");

        if (errors == 0) begin
            $display("PASS: START strobe test completed");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: START strobe test found %0d error(s)",
                   errors);
        end
    end

    initial begin
        #100000;
        $fatal(1, "FAIL: START strobe testbench timeout");
    end

endmodule
