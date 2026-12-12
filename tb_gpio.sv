
`timescale 1ns/1ps

module tb_gpio;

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

    wire [31:0] gpio_out;

    integer errors = 0;
    integer tests = 0;

    gpio_ip dut (
        .clk(clk),
        .rst(rst),
        .csr_gpio_0_data_out(gpio_out),

        .waddr(waddr),
        .wdata(wdata),
        .wen(wen),
        .wstrb(wstrb),
        .wready(wready),

        .raddr(raddr),
        .ren(ren),
        .rdata(rdata),
        .rvalid(rvalid)
    );

    always #5 clk = ~clk;

    task check_gpio;
        input [31:0] expected;
        input [200*8:1] test_name;
        begin
            tests = tests + 1;
            if (gpio_out !== expected) begin
                $display("FAIL: %0s | Expected=%h Actual=%h",
                         test_name, expected, gpio_out);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s | GPIO=%h",
                         test_name, gpio_out);
            end
        end
    endtask

    task write_gpio;
        input [31:0] address;
        input [31:0] data;
        input [3:0] strobe;
        begin
            @(negedge clk);
            waddr = address;
            wdata = data;
            wstrb = strobe;
            wen = 1'b1;

            @(negedge clk);
            wen = 1'b0;
            wstrb = 4'b0000;
        end
    endtask

    task read_gpio;
        input [31:0] address;
        input [31:0] expected;
        input [200*8:1] test_name;
        begin
            @(negedge clk);
            raddr = address;
            ren = 1'b1;

            @(posedge clk);
            #1;

            tests = tests + 1;
            if (rvalid !== 1'b1) begin
                $display("FAIL: %0s | rvalid should be 1", test_name);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s | rvalid asserted", test_name);
            end

            tests = tests + 1;
            if (rdata !== expected) begin
                $display("FAIL: %0s | Expected=%h Actual=%h",
                         test_name, expected, rdata);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s | RDATA=%h", test_name, rdata);
            end

            @(negedge clk);
            ren = 1'b0;
            raddr = 32'h0;

            @(posedge clk);
            #1;

            tests = tests + 1;
            if (rvalid !== 1'b0) begin
                $display("FAIL: %0s | rvalid did not deassert", test_name);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s | rvalid deasserted", test_name);
            end
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;

        waddr = 0;
        wdata = 0;
        wen = 0;
        wstrb = 0;

        raddr = 0;
        ren = 0;

        $display("------------------------------------");
        $display("GPIO standalone verification started");
        $display("------------------------------------");

        repeat (2) @(negedge clk);
        rst = 0;

        @(negedge clk);
        check_gpio(32'h00000000, "Reset value");

        if (wready !== 1'b1) begin
            $display("FAIL: Write ready is not asserted");
            errors = errors + 1;
        end else begin
            $display("PASS: Write ready is asserted");
        end
        tests = tests + 1;

        // Full-word write and read.
        write_gpio(32'h0, 32'hA5C369F0, 4'b1111);
        check_gpio(32'hA5C369F0, "Full-word write");

        read_gpio(32'h0, 32'hA5C369F0, "Full-word read");

        // Individual byte-lane writes.
        write_gpio(32'h0, 32'h00000012, 4'b0001);
        check_gpio(32'hA5C36912, "Byte 0 write");

        write_gpio(32'h0, 32'h00003400, 4'b0010);
        check_gpio(32'hA5C33412, "Byte 1 write");

        write_gpio(32'h0, 32'h00560000, 4'b0100);
        check_gpio(32'hA5563412, "Byte 2 write");

        write_gpio(32'h0, 32'h78000000, 4'b1000);
        check_gpio(32'h78563412, "Byte 3 write");

        // No byte lanes enabled.
        write_gpio(32'h0, 32'hFFFFFFFF, 4'b0000);
        check_gpio(32'h78563412, "Zero-strobe write");

        // Invalid write address must not modify GPIO.
        write_gpio(32'h4, 32'hFFFFFFFF, 4'b1111);
        check_gpio(32'h78563412, "Invalid-address write");

        // Invalid read address must return zero.
        read_gpio(32'h4, 32'h00000000, "Invalid-address read");

        // Confirm the valid register still retains its value.
        read_gpio(32'h0, 32'h78563412, "Register retention");

        // Verify rvalid remains asserted during consecutive read cycles.
        $display("------------------------------------");
        $display("GPIO consecutive-read verification");
        $display("------------------------------------");

        @(negedge clk);
        raddr = 32'h0;
        ren = 1'b1;

        repeat (4) begin
            @(posedge clk);
            #1;

            tests = tests + 1;
            if (rvalid !== 1'b1 || rdata !== 32'h78563412) begin
                $display("FAIL: Consecutive read | rvalid=%b rdata=%h",
                         rvalid, rdata);
                errors = errors + 1;
            end else begin
                $display("PASS: Consecutive read | rvalid=%b rdata=%h",
                         rvalid, rdata);
            end
        end

        @(negedge clk);
        ren = 1'b0;
        raddr = 32'h0;

        @(posedge clk);
        #1;

        tests = tests + 1;
        if (rvalid !== 1'b0) begin
            $display("FAIL: Consecutive-read response did not deassert");
            errors = errors + 1;
        end else begin
            $display("PASS: Consecutive-read response deasserted");
        end

        // Reset after writing data.
        @(negedge clk);
        rst = 1;

        repeat (2) @(negedge clk);
        rst = 0;

        check_gpio(32'h00000000, "Reset clears GPIO register");

        $display("------------------------------------");
        $display("GPIO tests completed : %0d", tests);
        $display("GPIO errors          : %0d", errors);
        $display("------------------------------------");

        if (errors == 0) begin
            $display("PASS: GPIO verification successful.");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: GPIO verification found %0d error(s).",
                   errors);
        end
    end

endmodule
