
`timescale 1ns/1ps

module tb_uart_tx;

    localparam CLK_PERIOD = 10;
    localparam BIT_CYCLES = 870;

    reg clk;
    reg rst;
    reg [7:0] data;
    reg valid;

    wire ready;
    wire uart_tx;

    integer errors;
    integer cycle_count;
    integer i;
    reg [7:0] received_data;

    uart_tx #(
        .clk_freq_hz(100_000_000),
        .baud_rate(115200)
    ) dut (
        .i_clk(clk),
        .i_rst(rst),
        .i_data(data),
        .i_valid(valid),
        .o_ready(ready),
        .o_uart_tx(uart_tx)
    );

    always #(CLK_PERIOD/2) clk = ~clk;

    always @(posedge clk)
        cycle_count <= cycle_count + 1;

    // Receive and check one UART frame.
    task receive_and_check(input [7:0] expected);
        begin
            // Wait for the start bit to begin.
            @(negedge uart_tx);

            // Sample at the center of the start bit.
            repeat (BIT_CYCLES/2) @(posedge clk);
            #1;

            if (uart_tx !== 1'b0) begin
                $display("ERROR: Invalid start bit");
                errors = errors + 1;
            end

            // Sample eight data bits, LSB first.
            received_data = 8'h00;

            for (i = 0; i < 8; i = i + 1) begin
                repeat (BIT_CYCLES) @(posedge clk);
                #1;
                received_data[i] = uart_tx;
            end

            if (received_data !== expected) begin
                $display("ERROR: Expected %h, received %h",
                         expected, received_data);
                errors = errors + 1;
            end
            else begin
                $display("PASS: Data byte %h", received_data);
            end

            // Sample stop bit.
            repeat (BIT_CYCLES) @(posedge clk);
            #1;

            if (uart_tx !== 1'b1) begin
                $display("ERROR: Invalid stop bit");
                errors = errors + 1;
            end
            else begin
                $display("PASS: Stop bit");
            end
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        data = 0;
        valid = 0;
        errors = 0;
        cycle_count = 0;

        $dumpfile("tb_uart_tx.vcd");
        $dumpvars(0, tb_uart_tx);

        // Reset and idle verification.
        repeat (5) @(negedge clk);
        rst = 0;

        @(posedge clk);
        #1;

        if (ready === 1'b1 && uart_tx === 1'b1)
            $display("PASS: Reset and idle state");
        else begin
            $display("ERROR: Reset and idle verification");
            errors = errors + 1;
        end

        // First byte.
        fork
            receive_and_check(8'hA5);
            begin
                // Allow receiver to start waiting before asserting valid.
                @(negedge clk);
                data = 8'hA5;
                valid = 1'b1;

                @(negedge clk);
                valid = 1'b0;
            end
        join

        wait (ready === 1'b1);
        $display("INFO: READY after first transmission at cycle %0d",
                 cycle_count);

        // Second byte.
        fork
            receive_and_check(8'h3C);
            begin
                @(negedge clk);
                data = 8'h3C;
                valid = 1'b1;

                @(negedge clk);
                valid = 1'b0;
            end
        join

        wait (ready === 1'b1);

        $display("--------------------------------");

        if (errors == 0) begin
            $display("PASS: UART transmitter test completed");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: UART transmitter test found %0d error(s)",
                   errors);
        end
    end

    // Timeout protection.
    initial begin
        #400000;
        $fatal(1, "ERROR: UART transmitter testbench timeout");
    end

    // Observe every TX transition.
    always @(uart_tx) begin
        if (rst === 1'b0)
            $display("TX: time=%0t cycle=%0d value=%b ready=%b",
                     $time, cycle_count, uart_tx, ready);
    end

endmodule
