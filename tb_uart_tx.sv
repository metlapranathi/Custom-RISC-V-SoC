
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
    integer start_cycle;
    integer transition_cycle;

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

    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    always @(posedge clk)
        cycle_count <= cycle_count + 1;

    // Check the transmitter's READY output.
    task check_ready;
        input expected;
        input [8*80-1:0] test_name;
        begin
            if (ready !== expected) begin
                $display("FAIL: %0s Expected READY=%b Actual=%b",
                         test_name, expected, ready);
                errors = errors + 1;
            end
            else begin
                $display("PASS: %0s", test_name);
            end
        end
    endtask

    // Receive and check one UART frame.
    task receive_and_check;
        input [7:0] expected;
        begin
            // Wait for the falling edge that starts the frame.
            @(negedge uart_tx);
            start_cycle = cycle_count;

            // Sample at the center of the start bit.
            repeat (BIT_CYCLES/2) @(posedge clk);
            #1;

            if (uart_tx !== 1'b0) begin
                $display("FAIL: Invalid start bit");
                errors = errors + 1;
            end
            else begin
                $display("PASS: Start bit");
            end

            // Sample eight data bits, LSB first.
            received_data = 8'h00;

            for (i = 0; i < 8; i = i + 1) begin
                repeat (BIT_CYCLES) @(posedge clk);
                #1;
                received_data[i] = uart_tx;
            end

            if (received_data !== expected) begin
                $display("FAIL: Expected %h, received %h",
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
                $display("FAIL: Invalid stop bit");
                errors = errors + 1;
            end
            else begin
                $display("PASS: Stop bit");
            end

            // Verify the TX output remains idle HIGH.
            repeat (BIT_CYCLES/2) @(posedge clk);
            #1;

            if (uart_tx !== 1'b1) begin
                $display("FAIL: TX did not return to idle HIGH");
                errors = errors + 1;
            end
            else begin
                $display("PASS: TX returns to idle HIGH");
            end
        end
    endtask

    // Measure the first start-to-data transition of the A5 frame.
    // A5 has bit 0 = 1, so the TX line rises at the first data bit.
    initial begin
        wait (rst === 1'b0);
        @(negedge uart_tx);
        start_cycle = cycle_count;

        @(posedge uart_tx);
        transition_cycle = cycle_count;

        if ((transition_cycle - start_cycle) == BIT_CYCLES) begin
            $display("PASS: First UART bit period = %0d clock cycles",
                     transition_cycle - start_cycle);
        end
        else begin
            $display("FAIL: First UART bit period expected %0d cycles, got %0d",
                     BIT_CYCLES, transition_cycle - start_cycle);
            errors = errors + 1;
        end
    end

    initial begin
        errors = 0;
        cycle_count = 0;

        rst = 1'b1;
        data = 8'h00;
        valid = 1'b0;

        $dumpfile("tb_uart_tx.vcd");
        $dumpvars(0, tb_uart_tx);

        $display("--------------------------------------");
        $display("UART transmitter verification");
        $display("--------------------------------------");

        // Reset and idle verification.
        repeat (5) @(negedge clk);
        rst = 1'b0;

        @(posedge clk);
        #1;

        if (uart_tx !== 1'b1) begin
            $display("FAIL: UART TX is not HIGH during idle");
            errors = errors + 1;
        end
        else begin
            $display("PASS: UART TX idle state is HIGH");
        end

        check_ready(1'b1, "READY is HIGH after reset");

        // First byte: A5.
        fork
            receive_and_check(8'hA5);

            begin
                @(negedge clk);
                data = 8'hA5;
                valid = 1'b1;

                @(negedge clk);
                valid = 1'b0;

                // READY should become LOW while transmitting.
                @(posedge clk);
                #1;
                check_ready(1'b0, "READY is LOW during first transmission");
            end
        join

        wait (ready === 1'b1);
        check_ready(1'b1, "READY returns HIGH after first transmission");

        // Confirm idle remains HIGH between transmissions.
        repeat (5) @(posedge clk);
        #1;

        if (uart_tx !== 1'b1) begin
            $display("FAIL: TX is not idle HIGH between transmissions");
            errors = errors + 1;
        end
        else begin
            $display("PASS: TX remains idle HIGH between transmissions");
        end

        // Second byte: 3C.
        fork
            receive_and_check(8'h3C);

            begin
                @(negedge clk);
                data = 8'h3C;
                valid = 1'b1;

                @(negedge clk);
                valid = 1'b0;

                @(posedge clk);
                #1;
                check_ready(1'b0, "READY is LOW during second transmission");
            end
        join

        wait (ready === 1'b1);
        check_ready(1'b1, "READY returns HIGH after second transmission");

        // Final idle verification.
        repeat (5) @(posedge clk);
        #1;

        if (uart_tx !== 1'b1) begin
            $display("FAIL: Final TX idle state is not HIGH");
            errors = errors + 1;
        end
        else begin
            $display("PASS: Final TX idle state is HIGH");
        end

        $display("--------------------------------------");
        $display("UART transmitter errors: %0d", errors);
        $display("--------------------------------------");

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
        $fatal(1, "FAIL: UART transmitter testbench timeout");
    end

endmodule
