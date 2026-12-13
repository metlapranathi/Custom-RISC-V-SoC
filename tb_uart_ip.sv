
`timescale 1ns/1ps

module tb_uart_ip;

    localparam CLK_PERIOD = 10;
    localparam BIT_CYCLES = 870;

    localparam ADDR_DATA = 32'h00000000;
    localparam ADDR_STAT = 32'h00000004;
    localparam ADDR_CTRL = 32'h00000008;

    reg clk;
    reg rst;

    reg  [31:0] waddr;
    reg  [31:0] wdata;
    reg         wen;
    reg  [3:0]  wstrb;
    wire        wready;

    reg  [31:0] raddr;
    reg         ren;
    wire [31:0] rdata;
    wire        rvalid;

    wire uart_tx;

    integer errors;

    reg [7:0] received_byte;
    reg [31:0] read_value;
    reg [31:0] busy_status_value;

    // ---------------------------------------------------------
    // UART IP instance
    // ---------------------------------------------------------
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

    // ---------------------------------------------------------
    // Clock generation: 100 MHz
    // ---------------------------------------------------------
    always #(CLK_PERIOD/2) clk = ~clk;

    // ---------------------------------------------------------
    // Bus write task
    // ---------------------------------------------------------
    task bus_write;
    input [31:0] address;
    input [31:0] data;
    input [3:0] strobe;

    begin
        @(negedge clk);

        if (wready !== 1'b1) begin
            $display("FAIL: Write interface not ready at address 0x%08h",
                     address);
            errors = errors + 1;
        end
        else begin
            $display("PASS: Write interface ready at address 0x%08h",
                     address);
        end

        waddr = address;
        wdata = data;
        wstrb = strobe;
        wen   = 1'b1;

        @(negedge clk);

        wen   = 1'b0;
        wstrb = 4'b0000;
        waddr = 32'h0;
        wdata = 32'h0;
    end
endtask
    // ---------------------------------------------------------
    // Bus read task
    // ---------------------------------------------------------
    task bus_read;
        input [31:0] address;
        output [31:0] data;

        begin
            @(negedge clk);

            raddr = address;
            ren   = 1'b1;

            @(posedge clk);
            #1;

            data = rdata;

            if (rvalid !== 1'b1) begin
                $display("FAIL: UART read 0x%08h | rvalid not asserted",
                         address);
                errors = errors + 1;
            end

            @(negedge clk);

            ren   = 1'b0;
            raddr = 32'h0;

            @(posedge clk);
            #1;

            if (rvalid !== 1'b0) begin
                $display("FAIL: UART read 0x%08h | rvalid did not deassert",
                         address);
                errors = errors + 1;
            end
        end
    endtask

    // ---------------------------------------------------------
    // Register readback check
    // ---------------------------------------------------------
    task check_register;
        input [31:0] address;
        input [31:0] expected;

        reg [31:0] actual;

        begin
            bus_read(address, actual);

            if (actual === expected) begin
                $display(
                    "PASS: Register 0x%08h = 0x%08h",
                    address, actual
                );
            end
            else begin
                $display(
                    "FAIL: Register 0x%08h expected 0x%08h, got 0x%08h",
                    address, expected, actual
                );

                errors = errors + 1;
            end
        end
    endtask

    // ---------------------------------------------------------
    // UART receiver: 8 data bits, no parity, 1 stop bit
    // ---------------------------------------------------------
    task receive_uart_byte;
        output [7:0] data;

        integer bit_index;

        begin
            data = 8'h00;

            // Wait for falling edge of UART start bit.
            @(negedge uart_tx);

            // Sample at the middle of the start bit.
            #((BIT_CYCLES * CLK_PERIOD)/2);

            if (uart_tx !== 1'b0) begin
                $display("FAIL: UART start bit was not low");
                errors = errors + 1;
            end
            else begin
                $display("PASS: UART start bit");
            end

            // Sample eight data bits, LSB first.
            for (bit_index = 0; bit_index < 8;
                 bit_index = bit_index + 1) begin

                #(BIT_CYCLES * CLK_PERIOD);

                data[bit_index] = uart_tx;
            end

            // Sample the stop bit.
            #(BIT_CYCLES * CLK_PERIOD);

            if (uart_tx !== 1'b1) begin
                $display("FAIL: UART stop bit was not high");
                errors = errors + 1;
            end
            else begin
                $display("PASS: UART stop bit");
            end

            $display(
                "UART received byte: 0x%02h",
                data
            );
        end
    endtask

    // ---------------------------------------------------------
    // Main test sequence
    // ---------------------------------------------------------
    initial begin

        // Initialize clock and reset.
        clk = 1'b0;
        rst = 1'b1;

        // Initialize write interface.
        waddr = 32'h0;
        wdata = 32'h0;
        wen   = 1'b0;
        wstrb = 4'b0000;

        // Initialize read interface.
        raddr = 32'h0;
        ren   = 1'b0;

        errors        = 0;
        received_byte = 8'h00;

        // Waveform generation.
        $dumpfile("tb_uart_ip.vcd");
        $dumpvars(0, tb_uart_ip);

        $display("------------------------------------");
        $display("UART IP integration test started");
        $display("------------------------------------");

        // Apply reset.
        repeat (5) @(negedge clk);

        rst = 1'b0;

        repeat (2) @(negedge clk);

        // -----------------------------------------------------
        // TEST 1: READY reset value
        // -----------------------------------------------------
        bus_read(ADDR_STAT, read_value);

        if (read_value[5] === 1'b1) begin
            $display("PASS: READY is high after reset");
        end
        else begin
            $display("FAIL: READY reset value is incorrect");
            errors = errors + 1;
        end

        // -----------------------------------------------------
        // TEST 2: U_DATA write and readback
        // -----------------------------------------------------
        bus_write(
            ADDR_DATA,
            32'h000000A5,
            4'b0001
        );

        check_register(
            ADDR_DATA,
            32'h000000A5
        );

        // -----------------------------------------------------
        // TEST 3: Byte strobe protection
        // -----------------------------------------------------
        // U_DATA occupies byte lane 0.
        // Writing with lane 0 disabled must not change it.

        bus_write(
            ADDR_DATA,
            32'h0000003C,
            4'b0010
        );

        check_register(
            ADDR_DATA,
            32'h000000A5
        );

        // -----------------------------------------------------
        // TEST 4: Invalid register address
        // -----------------------------------------------------
        bus_read(32'h0000000C, read_value);

        if (read_value === 32'h00000000) begin
            $display("PASS: Invalid register read returns zero");
        end
        else begin
            $display(
                "FAIL: Invalid register read returned 0x%08h",
                read_value
            );

            errors = errors + 1;
        end

        // -----------------------------------------------------
        // TEST 5: Actual UART transmission
        // -----------------------------------------------------
        // Start the receiver and bus write concurrently.

        $display("INFO: Starting UART transmission");

        fork
            begin
                receive_uart_byte(received_byte);
            end

            begin
                bus_write(
                    ADDR_CTRL,
                    32'h00000200,
                    4'b0010
                );
            end

            begin
                // Check READY while the UART is transmitting.
                repeat (5) @(negedge clk);
                bus_read(ADDR_STAT, busy_status_value);
            end
        join
        // Verify the integrated UART output returns to idle HIGH.
repeat (BIT_CYCLES/2) @(posedge clk);
#1;

if (uart_tx === 1'b1) begin
    $display("PASS: Integrated UART TX returns to idle HIGH");
end
else begin
    $display("FAIL: Integrated UART TX did not return to idle HIGH");
    errors = errors + 1;
end

        if (busy_status_value[5] === 1'b0) begin
            $display("PASS: READY is low during UART transmission");
        end
        else begin
            $display(
                "FAIL: READY should be low during transmission, status=0x%08h",
                busy_status_value
            );
            errors = errors + 1;
        end

        if (received_byte === 8'hA5) begin
            $display(
                "PASS: UART transmitted the programmed byte"
            );
        end
        else begin
            $display(
                "FAIL: Expected 0xA5, received 0x%02h",
                received_byte
            );

            errors = errors + 1;
        end


        // -----------------------------------------------------
        // TEST 6: READY and TX_DONE after first transmission
        // -----------------------------------------------------

        // Wait for transmitter and registered status to settle.
        repeat ((2*BIT_CYCLES) + 5) @(negedge clk);

        bus_read(ADDR_STAT, read_value);

        if (read_value[5] === 1'b1) begin
            $display("PASS: READY returned high after first transmission");
        end
        else begin
            $display("FAIL: READY did not return high");
            errors = errors + 1;
        end

        if (read_value[13] === 1'b1) begin
            $display("PASS: TX_DONE is set after first transmission");
        end
        else begin
            $display("FAIL: TX_DONE was not set after first transmission");
            errors = errors + 1;
        end

        // The read above captures the old status value and clears
        // the internal TX_DONE register on the same clock edge.

        // -----------------------------------------------------
        // TEST 7: TX_DONE clear-on-read
        // -----------------------------------------------------

        bus_read(ADDR_STAT, read_value);

        if (read_value[13] === 1'b0) begin
            $display("PASS: TX_DONE cleared after U_STAT read");
        end
        else begin
            $display("FAIL: TX_DONE did not clear after U_STAT read");
            errors = errors + 1;
        end

        // -----------------------------------------------------
        // TEST 8: Second UART transmission
        // -----------------------------------------------------

        received_byte = 8'h00;

        $display("INFO: Starting second UART transmission");

        fork
            begin
                receive_uart_byte(received_byte);
            end

            begin
                bus_write(
                    ADDR_CTRL,
                    32'h00000200,
                    4'b0010
                );
            end
        join

        // Verify idle state after the second transmission.
repeat (BIT_CYCLES/2) @(posedge clk);
#1;

if (uart_tx === 1'b1) begin
    $display("PASS: Integrated UART TX idle after second transmission");
end
else begin
    $display("FAIL: Integrated UART TX not idle after second transmission");
    errors = errors + 1;
end

        if (received_byte === 8'hA5) begin
            $display("PASS: Second UART transmission sent 0xA5");
        end
        else begin
            $display(
                "FAIL: Second transmission expected 0xA5, received 0x%02h",
                received_byte
            );
            errors = errors + 1;
        end

        // -----------------------------------------------------
        // TEST 9: TX_DONE sets again after second transmission
        // -----------------------------------------------------

        repeat ((2*BIT_CYCLES) + 5) @(negedge clk);

        bus_read(ADDR_STAT, read_value);

        if (read_value[5] === 1'b1 &&
            read_value[13] === 1'b1) begin
            $display("PASS: READY and TX_DONE set after second transmission");
        end
        else begin
            $display(
                "FAIL: Incorrect second transmission status: 0x%08h",
                read_value
            );
            errors = errors + 1;
        end

        // -----------------------------------------------------
        // TEST 10: TX_DONE clears again after second read
        // -----------------------------------------------------

        bus_read(ADDR_STAT, read_value);

        if (read_value[13] === 1'b0) begin
            $display("PASS: TX_DONE cleared after second U_STAT read");
        end
        else begin
            $display("FAIL: TX_DONE remained set after second U_STAT read");
            errors = errors + 1;
        end

        // -----------------------------------------------------
        // FINAL RESULT
        // -----------------------------------------------------
        $display("------------------------------------");

        if (errors == 0) begin
            $display("PASS: UART IP integration test completed");
            $finish;
        end
        else begin
            $fatal(1,
                   "FAIL: UART IP integration test found %0d error(s)",
                   errors);
        end
    end

    // ---------------------------------------------------------
    // Global simulation timeout
    // ---------------------------------------------------------
    initial begin
        #500000;
        $fatal(1, "FAIL: UART IP testbench timeout");
    end

endmodule
