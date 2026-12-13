
`timescale 1ns/1ps

module tb_memory;

    reg clk;
    reg [31:0] mem_addr;
    wire [31:0] mem_rdata;
    reg mem_rstrb;
    reg [31:0] mem_wdata;
    reg [3:0] mem_wmask;

    integer errors;
    reg [31:0] read_value;

    // Four 32-bit words = 16 bytes.
    Memory #(
        .MEM_FILE(""),
        .SIZE(4)
    ) dut (
        .clk(clk),
        .mem_addr(mem_addr),
        .mem_rdata(mem_rdata),
        .mem_rstrb(mem_rstrb),
        .mem_wdata(mem_wdata),
        .mem_wmask(mem_wmask)
    );

    always #5 clk = ~clk;

    // Write one word using the selected byte lanes.
    task write_memory;
        input [31:0] addr;
        input [31:0] data;
        input [3:0] mask;
        begin
            @(negedge clk);
            mem_addr  = addr;
            mem_wdata = data;
            mem_wmask = mask;

            @(posedge clk);
            #1;

            @(negedge clk);
            mem_wmask = 4'b0000;
        end
    endtask

    // Perform a synchronous read and capture the registered output.
    task read_memory;
        input [31:0] addr;
        output [31:0] data;
        begin
            @(negedge clk);
            mem_addr  = addr;
            mem_rstrb = 1'b1;

            @(posedge clk);
            #1;
            data = mem_rdata;

            @(negedge clk);
            mem_rstrb = 1'b0;
        end
    endtask

    task check_value;
        input [31:0] actual;
        input [31:0] expected;
        input [8*64-1:0] test_name;
        begin
            if (actual !== expected) begin
                $display(
                    "FAIL: %0s | Expected=%08h Actual=%08h",
                    test_name, expected, actual
                );
                errors = errors + 1;
            end
            else begin
                $display(
                    "PASS: %0s | Value=%08h",
                    test_name, actual
                );
            end
        end
    endtask

    task check_read;
        input [31:0] addr;
        input [31:0] expected;
        input [8*64-1:0] test_name;
        begin
            read_memory(addr, read_value);
            check_value(read_value, expected, test_name);
        end
    endtask

    initial begin
        clk        = 1'b0;
        mem_addr   = 32'h00000000;
        mem_wdata  = 32'h00000000;
        mem_wmask  = 4'b0000;
        mem_rstrb  = 1'b0;
        errors     = 0;
        read_value = 32'h00000000;

        $display("========================================");
        $display("      SYNCHRONOUS MEMORY TESTBENCH");
        $display("========================================");

        // Allow memory initialization to complete.
        repeat (2) @(negedge clk);

        // Test 1: Full-word write and read.
        write_memory(32'h00000000, 32'h11223344, 4'b1111);
        check_read(
            32'h00000000, 32'h11223344,
            "Full-word write and read"
        );

        // Test 2: Independently verify byte lane 0.
        write_memory(32'h00000000, 32'h000000DD, 4'b0001);
        check_read(
            32'h00000000, 32'h112233DD,
            "Byte lane 0 write"
        );

        // Test 3: Independently verify byte lane 1.
        write_memory(32'h00000000, 32'h0000EE00, 4'b0010);
        check_read(
            32'h00000000, 32'h1122EEDD,
            "Byte lane 1 write"
        );

        // Test 4: Independently verify byte lane 2.
        write_memory(32'h00000000, 32'h00FF0000, 4'b0100);
        check_read(
            32'h00000000, 32'h11FFEEDD,
            "Byte lane 2 write"
        );

        // Test 5: Independently verify byte lane 3.
        write_memory(32'h00000000, 32'h77000000, 4'b1000);
        check_read(
            32'h00000000, 32'h77FFEEDD,
            "Byte lane 3 write"
        );

        // Test 6: Combined non-adjacent byte lanes.
        write_memory(32'h00000000, 32'hAA00BB00, 4'b1010);
        check_read(
            32'h00000000, 32'hAAFFBBDD,
            "Combined byte lanes 1 and 3"
        );

        // Test 7: Zero strobe must preserve the stored word.
        write_memory(32'h00000000, 32'hFFFFFFFF, 4'b0000);
        check_read(
            32'h00000000, 32'hAAFFBBDD,
            "Zero-strobe write protection"
        );

        // Test 8: Write a different word.
        write_memory(32'h00000004, 32'h12345678, 4'b1111);
        check_read(
            32'h00000004, 32'h12345678,
            "Second word write and read"
        );

        // Test 9: Writing word 1 must not modify word 0.
        check_read(
            32'h00000000, 32'hAAFFBBDD,
            "Neighbouring word isolation"
        );

        // Test 10: Access the final valid word (word index 3).
        write_memory(32'h0000000C, 32'hDEADBEEF, 4'b1111);
        check_read(
            32'h0000000C, 32'hDEADBEEF,
            "Last valid word"
        );

        // Test 11: Out-of-range write must not corrupt valid memory.
        write_memory(32'h00000010, 32'hFFFFFFFF, 4'b1111);
        check_read(
            32'h0000000C, 32'hDEADBEEF,
            "Out-of-range write protection"
        );

        // Test 12: Out-of-range read must retain previous read data.
        read_memory(32'h00000010, read_value);
        check_value(
            read_value, 32'hDEADBEEF,
            "Out-of-range read retains previous output"
        );

        // Test 13: Establish valid output, then verify disabled-read retention.
        check_read(
            32'h0000000C, 32'hDEADBEEF,
            "Establish previous read output"
        );

        @(negedge clk);
        mem_addr  = 32'h00000000;
        mem_rstrb = 1'b0;

        @(posedge clk);
        #1;
        read_value = mem_rdata;

        check_value(
            read_value, 32'hDEADBEEF,
            "Disabled read retains previous output"
        );

        // Test 14: Low address bits are ignored for word selection.
        write_memory(32'h00000002, 32'hCAFEBABE, 4'b1111);
        check_read(
            32'h00000000, 32'hCAFEBABE,
            "Unaligned address selects same word"
        );

        // Test 15: Simultaneous read and write to the same address.
        // With nonblocking assignments, the read observes the old value.
        @(negedge clk);
        mem_addr  = 32'h00000000;
        mem_wdata = 32'h55667788;
        mem_wmask = 4'b1111;
        mem_rstrb = 1'b1;

        @(posedge clk);
        #1;
        read_value = mem_rdata;

        check_value(
            read_value, 32'hCAFEBABE,
            "Simultaneous read/write returns old data"
        );

        @(negedge clk);
        mem_wmask = 4'b0000;
        mem_rstrb = 1'b0;

        // The following read must return the newly written value.
        check_read(
            32'h00000000, 32'h55667788,
            "Read after simultaneous write returns new data"
        );

        $display("----------------------------------------");
        $display("Memory verification errors: %0d", errors);
        $display("----------------------------------------");

        if (errors == 0) begin
            $display("PASS: All memory tests successful.");
            $finish;
        end
        else begin
            $fatal(
                1,
                "FAIL: Memory testbench found %0d error(s).",
                errors
            );
        end
    end

    // Timeout protection.
    initial begin
        #100000;
        $fatal(1, "FAIL: Memory testbench timeout.");
    end

endmodule
