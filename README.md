Custom RISC-V SoC with Memory-Mapped GPIO and UART TX
A simulation-based RISC-V System-on-Chip (SoC) integration project using an existing FemtoRV32 Quark RV32I processor, on-chip memory, memory-mapped GPIO, and a UART transmitter. The project includes bare-metal firmware, peripheral register interfaces, SystemVerilog testbenches, an automated Icarus Verilog regression script, and GTKWave waveform evidence.
Project scope: This is an RTL simulation and integration project. It does not claim a completed FPGA synthesis, bitstream, physical board test, or physical LED validation. The FemtoRV32 Quark CPU is an existing processor core integrated into the SoC; it was not designed from scratch for this project.

Project overview
The processor fetches and executes firmware from on-chip memory. When firmware accesses a memory-mapped peripheral address, the address decoder selects GPIO or UART. GPIO stores an output value, while the UART register interface controls a serial transmitter.

The firmware is written in C with startup assembly. The RISC-V toolchain compiles and links it, and the resulting HEX image is loaded into the RTL memory using $readmemh.
Architecture
                     FemtoRV32 Quark
                            |
                   CPU memory interface
            (address, write data, byte mask, read strobe)
                            |
                      top-level SoC
                            |
                     Address decoder
                    /       |       \
                   /        |        \
                Memory     GPIO     UART IP
                  |          |         |
             firmware.hex   GPIO     UART registers
                           register  DATA / STATUS / CONTROL
                              |         |
                         leds[4:0]  UART transmitter
                                          |
                                       uart_tx
Main RTL blocks
File	Responsibility
src/femtorv32_quark.v	Existing FemtoRV32 Quark RV32I processor core.
src/Memory.v	32-bit on-chip memory with byte-lane writes, synchronous reads, address-range checking, and optional HEX initialization.
src/device_select.v	Decodes the CPU address and selects memory, GPIO, or UART.
src/top.v	Connects the processor, memory, decoder, GPIO and UART; selects read data for the CPU.
src/gpio_ip.v	Memory-mapped GPIO register interface.
src/regs_uart.v	UART DATA, STATUS and CONTROL register logic.
src/uart_ip.v	Connects the UART register interface to the transmitter and generates the TX_DONE event.
src/uart_tx.v	UART serial transmitter.


Address map
The current decoder uses the following address regions:
Block	Address range	Description
On-chip memory	0x00000000–`0x00000FFF`	4 KiB memory window (1,024 × 32-bit words).
GPIO	0x40000000–`0x4FFFFFFF`	GPIO peripheral region. The implemented GPIO register is at local offset 0x0.
UART	0x50000000–`0x5FFFFFFF`	UART peripheral region. The implemented registers are at offsets 0x0, 0x4, and 0x8.


Peripheral register map
GPIO
Register	Local offset	Full address	Purpose
GPIO_0	0x0	0x40000000	32-bit read/write GPIO output register. The low five bits are connected to leds[4:0].


UART
Register / field	Local offset	Full address	Field	Purpose
U_DATA	0x0	0x50000000	DATA[7:0]	Byte to transmit.
U_STAT	0x4	0x50000004	READY[5]	Indicates that the transmitter can accept a byte.
U_STAT	0x4	0x50000004	TX_DONE[13]	Sticky transmit-completion indication, cleared by a status read according to the register logic.
U_CTRL	0x8	0x50000008	START[9]	Requests a transmission. This field is in byte lane 1, so the write uses wstrb[1].


Firmware
The firmware is in firmware/ and is built for RV32I using the RISC-V GCC toolchain.
- firmware/main.c sends the message RISC-V SoC ready!\r\n through UART TX and writes five one-hot GPIO values: 1, 2, 4, 8, and 16.
- firmware/start.S initializes the stack pointer, clears the BSS region, and calls main.
- firmware/sections.lds defines the firmware and stack memory layout and includes an assertion to prevent the linked program from overlapping the reserved stack region.
- firmware/Makefile builds the firmware outputs, including the ELF, binary, HEX image, disassembly and linker map.
- firmware/inc/ contains the C register definitions for GPIO and UART.
The RTL memory is 4 KiB. The linker layout reserves the lower 3 KiB (0x000–`0xBFF`) for firmware and the upper 1 KiB (0xC00–`0xFFF`) for the stack. The startup code sets the stack pointer to the linker-defined stack top (0x1000).

The SoC memory instance loads firmware/firmware.hex by default. Run the simulator from the repository root so that this relative path resolves, or update the parameter to match your chosen working directory.
UART operation
The UART is a transmitter-only implementation; there is no UART receiver in this project. The transmitter uses an 8N1 frame: one start bit, eight data bits sent least-significant bit first, and one stop bit.

The default transmitter parameters are a 100 MHz clock and 115,200 baud. The RTL calculates a counter reload value of 868. The verified simulation traces show approximately 870 clock cycles between shift-register updates. The cycle count is the safe quantity to report from these traces; do not infer a physical baud measurement from a VCD unless its time unit and clock period are explicitly established.

The firmware polls U_STAT.READY before loading the next byte. TX_DONE is implemented and verified in the register/peripheral tests, but the C firmware uses READY rather than polling TX_DONE.
Verification
The project contains eight self-checking simulation tests driven by run_regression.sh. The latest recorded full regression completed successfully with 8/8 tests passing.
Regression test	Testbench	Main checks
Device address decoder	tb_device_select.v	14 address cases covering the memory, GPIO and UART regions and invalid addresses.
Memory	tb_memory.sv	Read/write behaviour, full-word and partial-byte/halfword writes, zero write strobe, invalid accesses, and read-data retention.
GPIO	tb_gpio.sv	Reset, write/readback, byte lanes, zero strobe, invalid accesses, and consecutive reads.
UART transmitter	tb_uart_tx.sv	Standalone transmission of 0xA5 and 0x3C, including serial frame and bit timing checks.
UART START strobe	tb_uart_start_strobe.sv	Valid and invalid byte-lane access to the START field.
UART TX_DONE	tb_uart_tx_done.sv	Completion event, sticky status, clear-on-read behaviour, and simultaneous event/read priority.
UART IP integration	tb_uart_ip.sv	Register programming/readback, strobe handling, invalid read behaviour, two UART transmissions, READY and TX_DONE behaviour.
Full SoC integration	tb_processor.v	Runs the firmware on the integrated processor and checks the expected 19-byte UART message and five GPIO one-hot values, with a timeout.


The testbenches use explicit pass/fail checks and terminate with a fatal error on failure. The regression script checks each test's expected completion marker and returns a non-zero exit status if any test fails. A successful run ends with:
PASS: ALL REGRESSION TESTS SUCCESSFUL.
Running the build and regression
The following commands reflect the WSL development environment used for verification. Adjust the paths if your toolchains are installed elsewhere.
# From the repository root
export PATH="$HOME/riscv/bin:$HOME/oss-cad-suite/bin:$PATH"

# Build the bare-metal firmware and generate firmware/firmware.hex
make -C firmware

# Run all eight RTL regression tests
./run_regression.sh
The tested environment used Icarus Verilog from OSS CAD Suite, the riscv32-unknown-elf GCC toolchain, and GTKWave. Generated simulation outputs and waveforms are kept out of source control by .gitignore; passing-run waveform outputs are collected under the regression build directory.
Waveform evidence
The docs/waveforms/ directory contains GTKWave screenshots captured to support inspection of reset, instruction fetch, register accesses, UART frames, TX_DONE behaviour, GPIO outputs and firmware completion.
Screenshot	What it illustrates
[01 – SoC reset and instruction fetch](docs/waveforms/01_soc_reset_and_instruction_fetch.png)	Reset release and CPU instruction-fetch activity.
[02 – SoC UART register access](docs/waveforms/02_soc_uart_register_access.png)	CPU accesses to UART memory-mapped registers.
[03 – SoC first UART frame](docs/waveforms/03_soc_uart_first_frame_R.png)	First character's serial transmission from the integrated SoC.
[04 – SoC GPIO output sequence](docs/waveforms/04_soc_gpio_output_sequence.png)	GPIO output transitions from firmware writes.
[05 – SoC firmware completion](docs/waveforms/05_soc_firmware_completion.png)	End of the expected full-SoC firmware activity.
[06 – UART IP register programming/readback](docs/waveforms/06_uart_ip_register_programming_and_readback.png)	UART register-level programming and readback.
[07 – UART IP first transmission](docs/waveforms/07_uart_ip_first_transmission_A5.png)	First standalone UART IP transmission of 0xA5.
[08 – UART TX_DONE clear on read](docs/waveforms/08_uart_ip_tx_done_clear_on_read.png)	TX_DONE status and its clear-on-read behaviour.
[09 – UART IP second transmission](docs/waveforms/09_uart_ip_second_transmission_A5.png)	Second UART IP transmission.
[10 – Standalone UART `0xA5`](docs/waveforms/10_uart_tx_standalone_A5_frame.png)	Standalone transmitter frame for 0xA5.
[11 – Standalone UART `0x3C`](docs/waveforms/11_uart_tx_standalone_3C_frame.png)	Standalone transmitter frame for 0x3C.


Waveforms are visual evidence for the specific simulations shown. The self-checking testbench results are the primary pass/fail evidence; screenshots alone do not prove behaviour outside the tested scenarios.
Important design decisions and limitations
- Existing CPU core: FemtoRV32 Quark is integrated as an existing RV32I core; the project does not claim original CPU microarchitecture design.
- Simulation-only scope: No FPGA synthesis, pin constraints, bitstream generation, board programming or physical LED test is included.
- UART TX only: No UART RX is implemented.
- Fixed-latency CPU integration: The CPU's external mem_rbusy and mem_wbusy inputs are tied low. The generated peripheral wready/`rvalid` outputs are not used as a variable-latency handshake by the top-level CPU interface.
- UART reset behaviour: The UART transmitter's READY output and the wrapper's previous-READY sampling register are not explicitly reset in the current RTL. This is a known improvement opportunity, even though the current directed tests and integrated regression pass.
- UART timing: Report the verified cycle interval rather than claiming a measured physical baud rate unless the simulation time unit is explicitly configured and validated.
- Verification scope: The eight tests cover the listed directed and integration scenarios. They are not a UVM environment, formal verification, or proof of all possible input sequences.
- No physical performance claims: No synthesis area, maximum clock frequency, power, or hardware timing results are claimed.
Project structure
.
├── src/                         # Processor, memory, decoder and peripherals
├── firmware/                    # C firmware, startup assembly, linker script and Makefile
├── LICENSES/                    # Applicable third-party license texts and notices
├── docs/
│   └── waveforms/                # GTKWave screenshot evidence
├── tb_processor.v               # Full SoC integration testbench
├── tb_device_select.v            # Address decoder testbench
├── tb_memory.sv                 # Memory testbench
├── tb_gpio.sv                   # GPIO testbench
├── tb_uart_tx.sv                # Standalone UART transmitter testbench
├── tb_uart_start_strobe.sv      # UART START strobe testbench
├── tb_uart_tx_done.sv           # UART TX_DONE testbench
├── tb_uart_ip.sv                # UART IP integration testbench
├── run_regression.sh             # Automated eight-test regression
└── .gitignore                    # Excludes generated build and simulation outputs
Third-party software and source acknowledgements
This project incorporates or is based on material from multiple sources. See LICENSES/THIRD_PARTY_NOTICES.md and the license texts in LICENSES/ for the specific notices recorded for the FemtoRV32 Quark core, the CoreScore UART transmitter, and Corsair-generated artifacts.

The SoC was developed while following the Udemy course “Building a RISC-V SoC from Scratch!” by Mohamed Nasser, Abdulaziz El-Safty and Ramy Rabie. The course-provided starter material must be distinguished from the additional firmware, testbench, regression, debugging and documentation work. Attribution is not itself permission to redistribute copyrighted course files. Before making a repository containing course-provided source public, obtain the required written permission or replace those files with an independently implemented version whose publication rights are clear.

No blanket open-source license is applied to the complete repository by this README. Do not add a repository-wide license unless the rights to every included component have been checked and the project owner has chosen an appropriate license.
Possible future improvements
1. Reset UART READY and the wrapper's previous-READY register to deterministic values.
2. Define and implement a complete ready/valid or wait-state handshake if variable-latency peripherals are introduced.
3. Add broader randomized and assertion-based tests, plus coverage tracking.
4. Add a UART receiver and loopback verification if the project scope is expanded.
5. Add synthesis and FPGA validation only when a supported target board and constraints are available.
Project summary for a resume
Custom RISC-V SoC with Memory-Mapped GPIO and UART TX — Integrated an existing FemtoRV32 Quark RV32I core with on-chip memory, memory-mapped GPIO and UART TX; built bare-metal C/assembly firmware and a reproducible HEX initialization flow; developed SystemVerilog peripheral and SoC-level self-checking testbenches; and automated an eight-test Icarus Verilog regression with GTKWave waveform analysis.

Only include claims that you can explain and demonstrate from the source code and test results. Do not claim FPGA implementation or that you designed the FemtoRV32 CPU yourself.
