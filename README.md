Custom RISC-V SoC with Memory-Mapped GPIO and UART TX
A simulation-based RISC-V System-on-Chip (SoC) integration project built around an existing FemtoRV32 Quark RV32I processor, on-chip memory, memory-mapped GPIO, and a memory-mapped UART transmitter.

The repository brings together bare-metal firmware, peripheral register interfaces, SystemVerilog testbenches, an automated Icarus Verilog regression flow, and GTKWave waveform evidence.
Project scope: This is an RTL simulation and SoC integration project. It does not claim completed FPGA synthesis, bitstream generation, physical board testing, or physical LED validation. The FemtoRV32 Quark CPU is an existing processor core integrated into the SoC; the CPU microarchitecture was not designed from scratch for this project.

1. Project Overview
The processor fetches and executes firmware from on-chip memory. When the firmware accesses a memory-mapped peripheral address, the SoC address decoder selects the corresponding memory or peripheral path. Read data from the selected path is returned to the processor through the SoC's read-data selection logic.

The SoC integrates:
- An existing FemtoRV32 Quark RV32I processor core.
- 4 KiB of on-chip memory for firmware and stack.
- A memory-mapped GPIO output register.
- A memory-mapped UART transmitter with DATA, STATUS, and CONTROL registers.
- Bare-metal C firmware and startup assembly.
- SystemVerilog testbenches covering individual blocks, peripheral integration, and full-SoC operation.
- A regression script that builds the firmware and runs the eight simulation testbenches.
The firmware is written in C with startup assembly. The RISC-V toolchain compiles and links the program, and the resulting HEX image is loaded into RTL memory using $readmemh.
2. SoC Architecture
The diagram below shows the main integration and the return path for read data. It is a conceptual view of the top-level connections rather than a complete signal-level schematic.
                    FemtoRV32 Quark
                           |
                CPU memory interface
        (address, write data, byte mask, read strobe)
                           |
                           v
                      SoC top level
                         top.v
                           |
                    Address decoder
                    /      |      \
                   /       |       \
                  v        v        v
               Memory    GPIO     UART IP
                  |        |         |
            firmware.hex   GPIO   UART registers
                           regs   DATA / STATUS / CONTROL
                            |          |
                        leds[4:0]   UART transmitter
                                         |
                                       uart_tx
                                         |
                                      UART TX

             Memory read data  ---------\
             GPIO read data    ----------> Read-data mux ---> CPU
             UART read data    ---------/
Main RTL Blocks
File	Responsibility
src/femtorv32_quark.v	Existing FemtoRV32 Quark RV32I processor core.
src/Memory.v	32-bit on-chip memory with byte-lane writes, synchronous reads, address-range checking, and optional HEX initialization.
src/device_select.v	Decodes the CPU address and selects the memory, GPIO, or UART region.
src/top.v	Connects the processor, memory, decoder, GPIO, and UART; selects read data for the CPU.
src/gpio_ip.v	Memory-mapped GPIO register interface.
src/regs_uart.v	UART DATA, STATUS, and CONTROL register logic.
src/uart_ip.v	Connects the UART register interface to the transmitter and generates the TX_DONE event.
src/uart_tx.v	UART serial transmitter.


3. Memory Map
The current address decoder uses the following address regions:
Block	Address range	Description
On-chip memory	0x00000000–0x00000FFF	4 KiB memory window (1,024 × 32-bit words).
GPIO	0x40000000–0x4FFFFFFF	GPIO peripheral region. The implemented GPIO register is at local offset 0x0.
UART	0x50000000–0x5FFFFFFF	UART peripheral region. The implemented registers are at local offsets 0x0, 0x4, and 0x8.


Address-decoding note: GPIO and UART are selected using broad address regions. The peripheral interfaces then use local address offsets to select their registers. Therefore, register offsets can be mirrored within their respective decoded regions; the table above shows each register's canonical base address.
4. Peripheral Register Map
GPIO
Register	Local offset	Full address	Purpose
GPIO_0	0x0	0x40000000	32-bit read/write GPIO output register. The low five bits are connected to leds[4:0].


UART
Register / field	Local offset	Full address	Field	Purpose
U_DATA	0x0	0x50000000	DATA[7:0]	Byte to transmit.
U_STAT	0x4	0x50000004	READY[5]	Indicates that the transmitter can accept a byte.
U_STAT	0x4	0x50000004	TX_DONE[13]	Sticky transmit-completion indication. A status read clears this indication according to the register logic.
U_CTRL	0x8	0x50000008	START[9]	Write-triggered request to start a transmission. The field is in byte lane 1, so the write must assert wstrb[1].


UART Register Operation
1. Firmware polls U_STAT.READY before submitting another byte.
2. When READY is asserted, firmware writes the byte to U_DATA.
3. Firmware writes the START field in U_CTRL, using the byte strobe for lane 1.
4. The START write is treated as a strobe/request pulse; it is not intended to remain set as a persistent control value.
5. The transmitter sends the byte and returns to its ready/idle state.
6. TX_DONE records transmission completion as a sticky status indication and is cleared by reading U_STAT according to the implemented register logic.
The TX_DONE register behaviour is verified by a dedicated testbench, including the simultaneous completion-event and status-read case. The C firmware uses READY for transmit pacing; it does not poll TX_DONE.
5. Firmware and Memory Layout
The firmware is located in firmware/ and is built for RV32I using the riscv32-unknown-elf GCC toolchain.
File or directory	Responsibility
firmware/main.c	Sends RISC-V SoC ready!\r\n through UART TX and writes five one-hot GPIO values: 1, 2, 4, 8, and 16.
firmware/start.S	Initializes the stack pointer, clears the BSS region, and calls main.
firmware/sections.lds	Defines the firmware and stack memory layout and includes an assertion to prevent the linked program from overlapping the reserved stack region.
firmware/Makefile	Builds firmware outputs, including ELF, binary, HEX image, disassembly, and linker map.
firmware/inc/	Contains the C register definitions for GPIO and UART.
firmware/makehex.py	Converts the firmware binary into the fixed-size, little-endian 32-bit word format used by the RTL memory initialization file. It validates the input arguments and memory capacity and pads the final word/image as required.


Memory Layout
The RTL memory is 4 KiB (1,024 32-bit words). The linker layout reserves the lower 3 KiB for firmware and the upper 1 KiB for the stack.
Region	Address range	Size	Purpose
Firmware	0x000–0xBFF	3 KiB	Program code and data.
Stack	0xC00–0xFFF	1 KiB	Runtime stack.


The startup code sets the stack pointer to the linker-defined stack top at 0x1000, which is the address immediately above the 4 KiB memory window.

The SoC memory instance loads firmware/firmware.hex by default. Run simulations from the repository root so that this relative path resolves, or update the memory initialization parameter if using a different working directory.
Firmware Build Flow
C source + startup assembly + linker script
                    |
                    v
             RISC-V GCC toolchain
                    |
                    v
              ELF executable
                    |
          objcopy / binary conversion
                    |
                    v
               firmware.bin
                    |
             makehex.py conversion
                    |
                    v
              firmware.hex
                    |
            RTL memory $readmemh
6. UART Transmitter
The UART is a transmitter-only implementation. A UART receiver is not included in this project.

The transmitter uses an 8N1 frame:
- One start bit (logic LOW).
- Eight data bits, sent least-significant bit first.
- One stop bit (logic HIGH).
Configured and Observed Timing
Parameter	Value
Clock frequency used by the design/testbench	100 MHz
Configured baud rate	115,200 baud
RTL counter reload value	868
Observed interval in simulation	Approximately 870 clock cycles between shift-register updates


The cycle interval is the quantity checked by the simulation timing test. Do not present the VCD observation as a physical baud-rate measurement. A physical timing claim would require a clearly established time unit, clock period, and measurement methodology.
Transmitter Verification
The standalone transmitter testbench sends 0xA5 and 0x3C. It checks the serial start bit, all eight data bits, stop bit, READY behaviour, return to idle HIGH, and the observed bit timing. The UART IP integration testbench separately exercises register programming and two transmissions through the integrated peripheral path.
7. Verification
The project contains eight self-checking simulation testbenches driven by run_regression.sh. The latest recorded full regression completed successfully with 8/8 tests passing.
Regression Test Summary
Test	Testbench	Main verification scenarios
Device address decoder	tb_device_select.v	17 address checks covering the memory, GPIO, and UART regions, plus invalid addresses.
Memory	tb_memory.sv	Full-word writes, individual byte-lane writes, combined byte strobes, zero-strobe protection, invalid accesses, read-data retention, unaligned address selection, and simultaneous read/write behaviour.
GPIO	tb_gpio.sv	Reset, write/readback, byte-lane writes, zero strobe, invalid accesses, output retention, and consecutive reads.
UART transmitter	tb_uart_tx.sv	Standalone transmission of 0xA5 and 0x3C, including serial-frame, READY, idle-state, and bit-timing checks.
UART START strobe	tb_uart_start_strobe.sv	Valid START request, pulse deassertion, disabled byte lane, wrong register address, and zero-data cases.
UART TX_DONE	tb_uart_tx_done.sv	Completion event, sticky status, clear-on-read behaviour, read-valid response, and simultaneous event/read priority.
UART IP integration	tb_uart_ip.sv	Register programming/readback, START strobe handling, invalid read behaviour, two UART transmissions, READY, and TX_DONE behaviour.
Full SoC integration	tb_processor.v	Executes firmware on the integrated processor and checks the exact 19-byte UART message RISC-V SoC ready!\r\n, the five GPIO one-hot outputs, and timeout behaviour.


Full-SoC Test Result
The full-SoC test runs the firmware through the integrated processor and checks the UART output byte by byte. It also checks the expected five one-hot GPIO values. This verifies the firmware-to-SoC path across instruction fetch, memory accesses, address decoding, peripheral register accesses, and UART serial transmission for the tested program.
Regression Behaviour and Outputs
The testbenches contain explicit pass/fail checks and terminate with a fatal error on failure. The regression script:
- Checks that the required tools are available.
- Rebuilds the firmware.
- Validates the generated HEX image format and expected memory depth.
- Compiles and runs all eight testbenches.
- Checks each test's expected completion marker and scans the run output for failure indicators.
- Returns a non-zero exit status if any test fails.
- Collects generated simulation logs and selected VCD files under build/.
A successful run ends with:
PASS: ALL REGRESSION TESTS SUCCESSFUL.
8. Running the Build and Regression
The commands below reflect the WSL/Linux development environment used for verification. Adjust the toolchain paths if your installations are in different locations.
Prerequisites
- Icarus Verilog (iverilog and vvp).
- RISC-V GCC toolchain targeting RV32I (riscv32-unknown-elf-gcc and related binutils).
- Python 3.
- GNU Make.
- Bash.
- GTKWave for waveform inspection (optional for running the regression).
Configure the Toolchain Path
For the WSL environment used during development:
export PATH="$HOME/riscv/bin:$HOME/oss-cad-suite/bin:$PATH"
The regression script uses the riscv32-unknown-elf- tool prefix by default. To use another compatible prefix, set CROSS_COMPILE before running the script.
Build Firmware
From the repository root:
make -C firmware
Run All Eight RTL Tests
From the repository root:
./run_regression.sh
The regression script rebuilds the firmware as part of its execution, so running the standalone firmware build first is useful when you want to inspect the generated firmware artifacts separately, but it is not required before running the regression.
Inspect Generated Logs and Waveforms
The regression script creates generated outputs under build/, including logs and selected VCD waveforms. For example:
ls -lah build/logs/
ls -lah build/waves/
Open a generated waveform with GTKWave, for example:
gtkwave build/waves/full_soc.vcd
The exact available VCD files depend on the tests that generate waveforms. Generated build products are excluded from source control by .gitignore.
9. GTKWave Screenshot Evidence
The docs/waveforms/ directory contains GTKWave screenshots captured to support inspection of reset, instruction fetch, peripheral register accesses, UART frames, TX_DONE behaviour, GPIO outputs, and firmware completion.
Screenshot	What it illustrates
[01 – SoC reset and instruction fetch](docs/waveforms/01_soc_reset_and_instruction_fetch.png)	Reset release and CPU instruction-fetch activity.
[02 – SoC UART register access](docs/waveforms/02_soc_uart_register_access.png)	CPU accesses to UART memory-mapped registers.
[03 – SoC first UART frame](docs/waveforms/03_soc_uart_first_frame_R.png)	First character's serial transmission from the integrated SoC.
[04 – SoC GPIO output sequence](docs/waveforms/04_soc_gpio_output_sequence.png)	GPIO output transitions caused by firmware writes.
[05 – SoC firmware completion](docs/waveforms/05_soc_firmware_completion.png)	End of the expected full-SoC firmware activity.
[06 – UART IP register programming/readback](docs/waveforms/06_uart_ip_register_programming_and_readback.png)	UART register-level programming and readback.
[07 – UART IP first transmission](docs/waveforms/07_uart_ip_first_transmission_A5.png)	First UART IP transmission of 0xA5.
[08 – UART TX_DONE clear on read](docs/waveforms/08_uart_ip_tx_done_clear_on_read.png)	TX_DONE status and its clear-on-read behaviour.
[09 – UART IP second transmission](docs/waveforms/09_uart_ip_second_transmission_A5.png)	Second UART IP transmission.
[10 – Standalone UART `0xA5`](docs/waveforms/10_uart_tx_standalone_A5_frame.png)	Standalone transmitter frame for 0xA5.
[11 – Standalone UART `0x3C`](docs/waveforms/11_uart_tx_standalone_3C_frame.png)	Standalone transmitter frame for 0x3C.


Waveforms are visual evidence for the specific simulations shown. The self-checking testbench results are the primary pass/fail evidence; screenshots alone do not prove behaviour outside the tested scenarios.
10. Important Design Decisions and Limitations
- Existing CPU core: FemtoRV32 Quark is integrated as an existing RV32I core. The project does not claim original CPU microarchitecture design.
- Simulation-only scope: No FPGA synthesis, pin constraints, bitstream generation, board programming, or physical LED test is included.
- UART TX only: A UART receiver and UART loopback path are not implemented.
- Fixed-latency CPU integration: The CPU's external mem_rbusy and mem_wbusy inputs are tied low. The peripheral wready and rvalid outputs are not used as a variable-latency handshake by the top-level CPU interface.
- UART reset behaviour: The UART transmitter's READY output and the wrapper's previous-READY sampling register are not explicitly reset in the current RTL. This is a known improvement opportunity, even though the current directed tests and integrated regression pass.
- UART timing: The simulation checks a cycle interval. No physical baud-rate measurement or hardware timing result is claimed.
- Verification scope: The eight testbenches cover the directed and integration scenarios listed above. They are not a UVM environment, formal verification, or proof of all possible input sequences.
- No physical performance claims: No synthesis area, maximum clock frequency, power, or hardware timing results are claimed.
11. Project Structure
The following is a summary of the main project files and directories:
.
├── src/                         # Processor, memory, decoder, and peripheral RTL
├── firmware/                    # C firmware, startup assembly, linker script, and build files
├── docs/
│   └── waveforms/                # GTKWave screenshots
├── LICENSES/                    # Third-party notices and applicable license texts
├── tb_device_select.v            # Address decoder testbench
├── tb_memory.sv                  # Memory testbench
├── tb_gpio.sv                    # GPIO testbench
├── tb_uart_tx.sv                 # Standalone UART transmitter testbench
├── tb_uart_start_strobe.sv       # UART START strobe testbench
├── tb_uart_tx_done.sv            # UART TX_DONE register testbench
├── tb_uart_ip.sv                 # UART IP integration testbench
├── tb_processor.v                # Full-SoC firmware testbench
├── run_regression.sh             # Automated eight-test regression
└── .gitignore                    # Excludes generated build and simulation outputs
The regression script creates generated binaries, logs, run directories, and VCD waveforms under build/.
12. Third-Party Software and Source Acknowledgements
This project incorporates or is based on material from multiple sources. See LICENSES/THIRD_PARTY_NOTICES.md and the license texts in LICENSES/ for the notices recorded for:
- The FemtoRV32 Quark processor core.
- The CoreScore UART transmitter.
- Corsair-generated artifacts.
The SoC was developed while following the Udemy course “Building a RISC-V SoC from Scratch!” by Mohamed Nasser, Abdulaziz El-Safty, and Ramy Rabie. The course-provided starter material should be distinguished from the additional firmware, testbench, regression, debugging, and documentation work carried out for this project.

Important redistribution note: Attribution is not itself permission to redistribute copyrighted course files. Before publishing a repository that contains course-provided source or other course materials, obtain the required written permission or replace those files with independently implemented versions whose publication rights are clear. Check the terms for every third-party component before redistributing it.

No blanket open-source license is applied to the complete repository by this README. Do not add a repository-wide license unless the rights to every included component have been checked and the project owner has chosen an appropriate license.
13. Possible Future Improvements
1. Reset the UART READY output and the wrapper's previous-READY sampling register to deterministic values.
2. Define and implement a complete ready/valid or wait-state handshake if variable-latency peripherals are introduced.
3. Add broader randomized testing, assertions, and coverage tracking.
4. Add a UART receiver and loopback verification if the project scope is expanded.
5. Add synthesis and FPGA validation only when a supported target board and constraints are available.
14. Project Summary for a Resume
Custom RISC-V SoC with Memory-Mapped GPIO and UART TX

Integrated an existing FemtoRV32 Quark RV32I processor with on-chip memory, memory-mapped GPIO, and UART TX peripherals. Worked with the bare-metal C/assembly firmware flow and peripheral register interfaces; developed and extended self-checking SystemVerilog testbenches for block-level, peripheral-level, and full-SoC verification. Automated an eight-test Icarus Verilog regression and analysed simulation waveforms using GTKWave.

Only include claims that can be explained and demonstrated from the source code and test results. Do not claim FPGA implementation or that the FemtoRV32 CPU was designed from scratch.
