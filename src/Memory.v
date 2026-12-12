
module Memory #(
    parameter MEM_FILE = "",
    parameter SIZE = 1024
)(
    input             clk,
    input      [31:0] mem_addr,
    output reg [31:0] mem_rdata,
    input             mem_rstrb,
    input      [31:0] mem_wdata,
    input      [3:0]  mem_wmask
);

    // SIZE is the number of 32-bit words.
    // 1024 words = 4 KiB of memory.
    reg [31:0] MEM [0:SIZE-1];

    integer i;

    initial begin
        for (i = 0; i < SIZE; i = i + 1)
            MEM[i] = 32'h00000000;

        if (MEM_FILE != "")
            $readmemh(MEM_FILE, MEM);
    end

    // Convert byte address to 32-bit word index.
    wire [29:0] word_addr = mem_addr[31:2];

    // Access memory only when the address is within its range.
    wire addr_valid = (word_addr < SIZE);

    // Synchronous byte-enabled write.
    always @(posedge clk) begin
        if (addr_valid) begin
            if (mem_wmask[0])
                MEM[word_addr][7:0] <= mem_wdata[7:0];

            if (mem_wmask[1])
                MEM[word_addr][15:8] <= mem_wdata[15:8];

            if (mem_wmask[2])
                MEM[word_addr][23:16] <= mem_wdata[23:16];

            if (mem_wmask[3])
                MEM[word_addr][31:24] <= mem_wdata[31:24];
        end
    end

    // Synchronous read.
    always @(posedge clk) begin
        if (mem_rstrb && addr_valid)
            mem_rdata <= MEM[word_addr];
    end

endmodule
