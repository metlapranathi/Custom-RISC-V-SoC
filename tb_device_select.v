`timescale 1ns/1ps

module tb_device_select;

    reg  [31:0] addr;
    wire s0_sel_mem;
    wire s1_sel_gpio;
    wire s2_sel_uart;

    integer test_count;
    integer error_count;

    device_select dut (
        .addr(addr),
        .s0_sel_mem(s0_sel_mem),
        .s1_sel_gpio(s1_sel_gpio),
        .s2_sel_uart(s2_sel_uart)
    );

    task check_address;
        input [31:0] test_addr;
        input expected_mem;
        input expected_gpio;
        input expected_uart;
        begin
            addr = test_addr;
            #1;

            test_count = test_count + 1;

            if ({s2_sel_uart, s1_sel_gpio, s0_sel_mem} !==
                {expected_uart, expected_gpio, expected_mem}) begin

                $display("FAIL: Address=%h Expected=%b Actual=%b",
                         test_addr,
                         {expected_uart, expected_gpio, expected_mem},
                         {s2_sel_uart, s1_sel_gpio, s0_sel_mem});

                error_count = error_count + 1;
            end
            else begin
                $display("PASS: Address=%h Selection=%b",
                         test_addr,
                         {s2_sel_uart, s1_sel_gpio, s0_sel_mem});
            end
        end
    endtask

    initial begin
        test_count = 0;
        error_count = 0;
        addr = 32'h0;

        $display("===== Device Decoder Verification =====");

        // Memory boundary tests
        check_address(32'h00000000, 1, 0, 0);
        check_address(32'h00000004, 1, 0, 0);
        check_address(32'h00000FFC, 1, 0, 0);
        check_address(32'h00000FFF, 1, 0, 0);
        check_address(32'h00001000, 0, 0, 0);

        // GPIO region boundary tests
        check_address(32'h3FFFFFFF, 0, 0, 0);
        check_address(32'h40000000, 0, 1, 0);
        check_address(32'h40000004, 0, 1, 0);
        check_address(32'h4FFFFFFF, 0, 1, 0);

        // UART region boundary tests
        check_address(32'h50000000, 0, 0, 1);
        check_address(32'h50000004, 0, 0, 1);
        check_address(32'h5FFFFFFF, 0, 0, 1);
        check_address(32'h60000000, 0, 0, 0);

        // Unmapped address tests
        check_address(32'h00010000, 0, 0, 0);
        check_address(32'h0FFFFFFF, 0, 0, 0);
        check_address(32'h30000000, 0, 0, 0);
        check_address(32'hFFFFFFFF, 0, 0, 0);

        $display("----------------------------------------");
        $display("Tests executed : %0d", test_count);
        $display("Errors         : %0d", error_count);

        if (error_count == 0) begin
            $display("PASS: All decoder tests successful.");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: Decoder verification failed. Errors=%0d",
                   error_count);
        end
    end

endmodule
