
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

    // Directly test the UART register block through uart_ip.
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

    // Clock: 10 ns period.
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Drive the internal UART status inputs.
    // These hierarchical assignments isolate the register behavior
    // from the actual UART transmitter.

    // Read U_STAT and capture its registered read data.
    task read_status;
        begin
            @(negedge clk);
            raddr = 32'h4;
            ren = 1'b1;

            @(posedge clk);
            #1;
            $display("INFO: U_STAT read data = 0x%08h", rdata);

            @(negedge clk);
            ren = 1'b0;
            raddr = 32'h0;
        end
    endtask

    // Check the internal TX_DONE state.
    task check_tx_done;
        input expected;
        input [511:0] test_name;
        begin
            if (dut.uart_regs_interface_u0.csr_u_stat_tx_done_ff !== expected) begin
                $display("FAIL: %0s", test_name);
                $display("      Expected TX_DONE=%b, got %b",
                         expected,
                         dut.uart_regs_interface_u0.csr_u_stat_tx_done_ff);
                errors = errors + 1;
            end else begin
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

        $display("--------------------------------------");
        $display("UART TX_DONE status test");
        $display("--------------------------------------");

        repeat (3) @(negedge clk);
        rst = 1'b0;

        @(negedge clk);
        check_tx_done(1'b0, "TX_DONE is zero after reset");

// Test 1: Generate a completion event.
force dut.uart_regs_interface_u0.csr_u_stat_tx_done_in = 1'b1;

@(posedge clk);
#1;
check_tx_done(1'b1, "Completion event sets TX_DONE");

// Remove the event.
@(negedge clk);
release dut.uart_regs_interface_u0.csr_u_stat_tx_done_in;

@(posedge clk);
#1;
check_tx_done(1'b1, "TX_DONE remains set after event pulse");

        // Test 2: Read U_STAT.
        read_status();

        // The read edge clears the internal status register.
        @(posedge clk);
        #1;
        check_tx_done(1'b0, "Reading U_STAT clears TX_DONE");

// Test 3: Completion and read on the same clock edge.
@(negedge clk);
raddr = 32'h4;
ren = 1'b1;

force dut.uart_regs_interface_u0.csr_u_stat_tx_done_in = 1'b1;

@(posedge clk);
#1;
check_tx_done(1'b1,
              "Event wins simultaneous read");

// Release the event and read request.
@(negedge clk);
ren = 1'b0;
raddr = 0;
release dut.uart_regs_interface_u0.csr_u_stat_tx_done_in;

        // Test 4: The newly generated event remains sticky.
        repeat (2) @(posedge clk);
        #1;
        check_tx_done(1'b1, "New event remains set");

        $display("--------------------------------------");

        if (errors == 0) begin
            $display("PASS: All TX_DONE tests completed successfully");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: TX_DONE test found %0d error(s)", errors);
        end
    end

endmodule
