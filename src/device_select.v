
module device_select (
    input  [31:0] addr,
    output s0_sel_mem,
    output s1_sel_gpio,
    output s2_sel_uart
);

    // 4 KiB memory: 0x00000000 - 0x00000FFF
    wire mem_space  = (addr[31:12] == 20'h00000);

    // GPIO peripheral region: 0x40000000 - 0x4FFFFFFF
    wire gpio_space = (addr[31:28] == 4'h4);

    // UART peripheral region: 0x50000000 - 0x5FFFFFFF
    wire uart_space = (addr[31:28] == 4'h5);

    assign s0_sel_mem  = mem_space;
    assign s1_sel_gpio = gpio_space;
    assign s2_sel_uart = uart_space;

endmodule
