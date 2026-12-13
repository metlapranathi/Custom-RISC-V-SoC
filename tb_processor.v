`timescale 1ns/1ps
`default_nettype none

module tb_processor;

localparam integer CLK_PERIOD = 10;
    localparam integer UART_BIT_CYCLES = 870;
    localparam integer MESSAGE_LENGTH = 19;

reg clk;
    reg reset_n;

wire [4:0] leds;
    wire uart_tx;

    reg [7:0] expected_message [0:MESSAGE_LENGTH-1];

integer rx_count;
    integer rx_errors;
    integer bit_index;
    integer timeout_cycles;

reg [7:0] rx_byte;
    reg unexpected_uart_start;

reg [4:0] gpio_seen_mask;
    reg [4:0] last_leds;
    integer gpio_changes;
    integer gpio_expected_index;
    integer gpio_sequence_errors;

top dut (
        .clk(clk),
        .reset_n(reset_n),
        .leds(leds),
        .uart_tx(uart_tx)
    );

// 100 MHz system clock.
    always #(CLK_PERIOD/2) clk = ~clk;

// Expected firmware startup message:
    // "RISC-V SoC ready!\r\n"
    initial begin
        expected_message[0]  = "R";
        expected_message[1]  = "I";
        expected_message[2]  = "S";
        expected_message[3]  = "C";
        expected_message[4]  = "-";
        expected_message[5]  = "V";
        expected_message[6]  = " ";
        expected_message[7]  = "S";
        expected_message[8]  = "o";
        expected_message[9]  = "C";
        expected_message[10] = " ";
        expected_message[11] = "r";
        expected_message[12] = "e";
        expected_message[13] = "a";
        expected_message[14] = "d";
        expected_message[15] = "y";
        expected_message[16] = "!";
        expected_message[17] = 8'h0D;
        expected_message[18] = 8'h0A;
    end

// Initialize simulation signals.
    initial begin
        clk = 1'b0;
        reset_n = 1'b0;

rx_count = 0;
        rx_errors = 0;
        rx_byte = 8'h00;
        unexpected_uart_start = 1'b0;

gpio_seen_mask = 5'b00000;
        last_leds = 5'b00000;
        gpio_changes = 0;
        gpio_expected_index = 0;
        gpio_sequence_errors = 0;
    end

// Apply reset and release it after five clock cycles.
    initial begin
        repeat (5) @(negedge clk);
        reset_n = 1'b1;

$display("------------------------------------");
        $display("RISC-V SoC simulation started");
        $display("------------------------------------");
    end

// Generate waveform from the testbench.
    initial begin
        $dumpfile("tb_processor.vcd");
        $dumpvars(0, tb_processor);
    end

// Monitor and verify the five GPIO outputs.
    always @(posedge clk) begin
        if (!reset_n) begin
            gpio_seen_mask <= 5'b00000;
            last_leds <= 5'b00000;
            gpio_changes <= 0;
            gpio_expected_index <= 0;
            gpio_sequence_errors <= 0;
        end
        else if (leds !== last_leds) begin
            last_leds <= leds;
            gpio_changes <= gpio_changes + 1;

// Verify the exact repeating GPIO sequence.
            case (gpio_expected_index)
                0: if (leds !== 5'b00001)
                       gpio_sequence_errors <= gpio_sequence_errors + 1;
                1: if (leds !== 5'b00010)
                       gpio_sequence_errors <= gpio_sequence_errors + 1;
                2: if (leds !== 5'b00100)
                       gpio_sequence_errors <= gpio_sequence_errors + 1;
                3: if (leds !== 5'b01000)
                       gpio_sequence_errors <= gpio_sequence_errors + 1;
                4: if (leds !== 5'b10000)
                       gpio_sequence_errors <= gpio_sequence_errors + 1;
                default:
                       gpio_sequence_errors <= gpio_sequence_errors + 1;
            endcase

if (gpio_expected_index == 4)
                gpio_expected_index <= 0;
            else
                gpio_expected_index <= gpio_expected_index + 1;

case (leds)
                5'b00001: gpio_seen_mask <= gpio_seen_mask | 5'b00001;
                5'b00010: gpio_seen_mask <= gpio_seen_mask | 5'b00010;
                5'b00100: gpio_seen_mask <= gpio_seen_mask | 5'b00100;
                5'b01000: gpio_seen_mask <= gpio_seen_mask | 5'b01000;
                5'b10000: gpio_seen_mask <= gpio_seen_mask | 5'b10000;
                default: ;
            endcase
        end
    end

// Detect an unexpected new UART frame after the expected message.
    // The UART should remain idle high after all 19 expected bytes.
    always @(negedge uart_tx) begin
        if (reset_n && (rx_count >= MESSAGE_LENGTH)) begin
            unexpected_uart_start = 1'b1;

$display(
                "ERROR: Unexpected UART start edge after expected message."
            );
        end
    end

// UART receiver and expected-message checker.
    initial begin
        wait (reset_n == 1'b1);

forever begin
            // Wait for the falling edge of a UART start bit.
            @(negedge uart_tx);

// Sample the start bit near its midpoint.
            repeat (UART_BIT_CYCLES/2) @(negedge clk);

if (uart_tx !== 1'b0) begin
                $display("ERROR: Invalid UART start bit.");
                rx_errors = rx_errors + 1;
            end

// Receive eight data bits, least significant bit first.
            rx_byte = 8'h00;

for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                repeat (UART_BIT_CYCLES) @(negedge clk);
                rx_byte[bit_index] = uart_tx;
            end

// Check the stop bit.
            repeat (UART_BIT_CYCLES) @(negedge clk);

if (uart_tx !== 1'b1) begin
                $display("ERROR: Invalid UART stop bit.");
                rx_errors = rx_errors + 1;
            end

// Compare the received character with firmware output.
            if (rx_count < MESSAGE_LENGTH) begin
                if (rx_byte !== expected_message[rx_count]) begin
                    $display(
                        "ERROR: Byte %0d: received 0x%02h, expected 0x%02h",
                        rx_count, rx_byte, expected_message[rx_count]
                    );
                    rx_errors = rx_errors + 1;
                end
                else begin
                    if (rx_byte >= 8'h20 && rx_byte <= 8'h7E) begin
                        $display(
                            "UART RX[%0d]: 0x%02h ('%c') PASS",
                            rx_count, rx_byte, rx_byte
                        );
                    end
                    else begin
                        $display(
                            "UART RX[%0d]: 0x%02h PASS",
                            rx_count, rx_byte
                        );
                    end
                end
            end
            else begin
                $display(
                    "ERROR: Unexpected extra UART byte: 0x%02h",
                    rx_byte
                );
                rx_errors = rx_errors + 1;
            end

rx_count = rx_count + 1;
        end
    end

// Simulation timeout.
    initial begin
        wait (reset_n == 1'b1);

timeout_cycles = 250000;
        repeat (timeout_cycles) @(posedge clk);

$fatal(
            1,
            "TIMEOUT: Received %0d of %0d expected UART bytes.",
            rx_count, MESSAGE_LENGTH
        );
    end

// Final verification.
    initial begin
        wait (rx_count == MESSAGE_LENGTH);

// Allow time to detect any unexpected additional UART frames.
        repeat (20 * UART_BIT_CYCLES) @(posedge clk);
        repeat (100) @(posedge clk);

$display("------------------------------------");
        $display("UART bytes received : %0d", rx_count);
        $display("UART errors         : %0d", rx_errors);
        $display("Unexpected UART start: %b", unexpected_uart_start);
        $display("GPIO values observed: %05b", gpio_seen_mask);
        $display("GPIO transitions   : %0d", gpio_changes);
        $display("GPIO sequence errors: %0d", gpio_sequence_errors);
        $display("------------------------------------");

if (rx_count != MESSAGE_LENGTH)
            $fatal(1, "FAIL: Incorrect number of UART bytes received.");

if (rx_errors != 0)
            $fatal(1, "FAIL: UART verification errors detected.");

if (unexpected_uart_start !== 1'b0)
            $fatal(1, "FAIL: Unexpected UART transmission detected.");

if (gpio_seen_mask !== 5'b11111)
            $fatal(1, "FAIL: Not all five GPIO outputs were observed.");

if (gpio_sequence_errors != 0)
            $fatal(
                1,
                "FAIL: GPIO sequence errors detected: %0d",
                gpio_sequence_errors
            );

$display("PASS: UART message and GPIO verification successful.");
        $finish;
    end

endmodule

`default_nettype wire