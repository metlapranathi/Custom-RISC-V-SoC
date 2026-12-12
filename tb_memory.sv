
`timescale 1ns/1ps

module tb_memory;

    reg clk;
    reg [31:0] mem_addr;
    wire [31:0] mem_rdata;
    reg mem_rstrb;
    reg [31:0] mem_wdata;
    reg [3:0] mem_wmask;

    integer errors = 0;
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
            mem_wmask = 4'b0000;
        end
    endtask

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
            mem_rstrb = 1'b0;
        end
    endtask

    task check_value;
        input [31:0] actual;
        input [31:0] expected;
        input [8*50:1] test_name;
        begin
            if (actual !== expected) begin
                $display("FAIL: %0s | Expected=%h Actual=%h",
                         test_name, expected, actual);
                errors = errors + 1;
            end
            else begin
                $display("PASS: %0s | Value=%h",
                         test_name, actual);
            end
        end
    endtask

    initial begin
        clk       = 0;
        mem_addr  = 0;
        mem_wdata = 0;
        mem_wmask = 0;
        mem_rstrb = 0;

        // Allow memory initialization to complete.
        repeat (2) @(posedge clk);

        // Test 1: Full-word write and read.
        write_memory(32'h00000000, 32'h11223344, 4'b1111);
        read_memory(32'h00000000, read_value);
        check_value(read_value, 32'h11223344, "Full-word write/read");

        // Test 2: Write only the lowest byte.
        write_memory(32'h00000000, 32'hAABBCCDD, 4'b0001);
        read_memory(32'h00000000, read_value);
        check_value(read_value, 32'h112233DD, "Byte write");

        // Test 3: Write the lowest two bytes.
        write_memory(32'h00000000, 32'h0000BEEF, 4'b0011);
        read_memory(32'h00000000, read_value);
        check_value(read_value, 32'h1122BEEF, "Halfword write");

        // Test 4: Write only the upper two bytes.
        write_memory(32'h00000000, 32'hA1B2C3D4, 4'b1100);
        read_memory(32'h00000000, read_value);
        check_value(read_value, 32'hA1B2BEEF, "Upper byte lanes");

        // Test 5: Zero write mask must leave memory unchanged.
        write_memory(32'h00000000, 32'hFFFFFFFF, 4'b0000);
        read_memory(32'h00000000, read_value);
        check_value(read_value, 32'hA1B2BEEF, "Zero write mask");

        // Test 6: Access the final valid word.
        write_memory(32'h0000000C, 32'hDEADBEEF, 4'b1111);
        read_memory(32'h0000000C, read_value);
        check_value(read_value, 32'hDEADBEEF, "Last valid word");

        // Test 7: Invalid write must not corrupt valid memory.
        write_memory(32'h00000010, 32'hFFFFFFFF, 4'b1111);
        read_memory(32'h0000000C, read_value);
        check_value(read_value, 32'hDEADBEEF, "Out-of-range write protection");

        // Test 8: Invalid read must retain previous output.
        read_memory(32'h00000010, read_value);
        check_value(read_value, 32'hDEADBEEF, "Out-of-range read protection");

        // Test 9: Disabled read must retain the previous output.
        @(negedge clk);
        mem_addr = 32'h00000000;
        mem_rstrb = 1'b0;
        @(posedge clk);
        #1;
        read_value = mem_rdata;
        check_value(read_value, 32'hDEADBEEF, "Disabled read retains output");

        // Test 10: Low address bits are ignored by word addressing.
        read_memory(32'h00000003, read_value);
        check_value(read_value, 32'hA1B2BEEF, "Unaligned address selects same word");

        // Test 11: Simultaneous read/write to the same address.
        // With nonblocking assignments, the read returns the old value.
        @(negedge clk);
        mem_addr  = 32'h0000000C;
        mem_rstrb = 1'b1;
        mem_wdata = 32'hCAFEBABE;
        mem_wmask = 4'b1111;

        @(posedge clk);
        #1;
        read_value = mem_rdata;
        check_value(read_value, 32'hDEADBEEF, "Simultaneous read returns old data");

        mem_rstrb = 1'b0;
        mem_wmask = 4'b0000;

        // A later read must return the newly written value.
        read_memory(32'h0000000C, read_value);
        check_value(read_value, 32'hCAFEBABE, "Read after simultaneous write");

        $display("----------------------------------------");
        $display("Memory tests completed.");
        $display("Errors: %0d", errors);

        if (errors == 0) begin
            $display("PASS: All memory tests successful.");
            $finish;
        end
        else begin
            $fatal(1, "FAIL: Memory testbench found %0d error(s).",
                   errors);
        end
    end

endmodule
