# Custom RISC-V SoC with Memory-Mapped GPIO and UART TX

A simulation-based RISC-V System-on-Chip (SoC) integration project built around an existing **FemtoRV32 Quark RV32I processor**, 4 KiB of on-chip memory, a memory-mapped GPIO output peripheral, and a memory-mapped UART transmitter.

The repository combines SoC-level RTL integration, bare-metal firmware, peripheral register interfaces, self-checking SystemVerilog testbenches, an automated Icarus Verilog regression flow, and GTKWave waveform evidence.

> **Project scope:** This is an RTL design-integration and simulation project. It does not claim FPGA synthesis, bitstream generation, physical board testing, or physical LED validation. The FemtoRV32 Quark CPU is an existing processor core integrated into this SoC; the CPU microarchitecture was not designed from scratch for this project.

## 1. Project Overview

The processor fetches and executes firmware from on-chip memory. The CPU exposes a memory-style interface containing an address, write data, byte write mask, and read strobe. The SoC address decoder selects memory, GPIO, or UART. A read-data multiplexer returns data from the selected target to the processor.

The SoC integrates:

- An existing FemtoRV32 Quark RV32I processor core.
- 4 KiB of on-chip memory (1,024 words × 32 bits).
- A 32-bit memory-mapped GPIO output register; the lower five bits drive `leds[4:0]`.
- A memory-mapped, transmitter-only UART peripheral with DATA, STATUS, and CONTROL registers.
- Bare-metal C firmware, startup assembly, and a linker script.
- Eight self-checking RTL testbenches covering block-level, peripheral-level, and full-SoC behaviour.
- A regression script that rebuilds the firmware, compiles the testbenches, runs the simulations, checks their pass/fail results, and collects selected generated waveforms and logs.

## 2. SoC Architecture

```text
                         FemtoRV32 Quark
                                |
                     CPU memory interface
           (address, write data, byte mask, read strobe)
                                |
                                v
                          SoC top (`top.v`)
                                |
                         Address decoder
                         /      |      \
                        /       |       \
                       v        v        v
                    Memory    GPIO IP   UART IP
                       |         |         |
                 firmware.hex  GPIO_0   UART registers
                                 |      DATA/STATUS/CONTROL
                              leds[4:0]    |
                                          v
                                    UART transmitter
                                          |
                                       uart_tx

              Memory read data  -----------\
              GPIO read data    ------------> Read-data mux ---> CPU
              UART read data    -----------/
```

The diagram is a conceptual view of the top-level integration and read-data return path, not a complete signal-level schematic.

### Main RTL blocks

| File | Responsibility |
|---|---|
| `src/femtorv32_quark.v` | Existing FemtoRV32 Quark RV32I processor core. |
| `src/Memory.v` | 32-bit on-chip memory, byte-lane writes, synchronous reads, address-range checking, and optional HEX initialization. |
| `src/device_select.v` | Selects the memory, GPIO, or UART address region. |
| `src/top.v` | Connects the processor, memory, decoder, GPIO, and UART; selects read data for the CPU. |
| `src/gpio_ip.v` | Memory-mapped GPIO register interface. |
| `src/regs_uart.v` | UART DATA, STATUS, and CONTROL register logic. |
| `src/uart_ip.v` | Connects the UART register block to the transmitter and detects a transmit-completion event. |
| `src/uart_tx.v` | UART serial transmitter based on the acknowledged CoreScore design. |

## 3. Memory Map

The memory region is selected when `addr[31:12] == 20'h00000`. GPIO and UART are selected using the upper address nibble: `addr[31:28] == 4'h4` and `addr[31:28] == 4'h5`, respectively.

| Block | Address range / address | Description |
|---|---|---|
| On-chip memory | `0x00000000–0x00000FFF` | 4 KiB window, implemented as 1,024 × 32-bit words. |
| GPIO region | `0x40000000–0x4FFFFFFF` | GPIO-selected region; the implemented register is accessed at `0x40000000`. |
| UART region | `0x50000000–0x5FFFFFFF` | UART-selected region; implemented registers are accessed at `0x50000000`, `0x50000004`, and `0x50000008`. |

**Address-decode detail:** `device_select.v` selects GPIO when `addr[31:28] == 4'h4` and UART when `addr[31:28] == 4'h5`. In `top.v`, the lower 28 address bits are passed to the selected peripheral with the upper four bits replaced by zero. The peripheral register logic then compares that 32-bit local address against the exact offsets `0x0`, `0x4`, and `0x8`. Therefore, use the canonical full addresses shown in the register map; do not assume every address inside a selected 256 MiB region is a valid register address.

### On-chip memory implementation

- `SIZE` is configured to 1,024 words in the SoC, giving 4 KiB of storage.
- The word index is derived from `mem_addr[31:2]`.
- Writes are byte-enabled using the four bits of `mem_wmask`.
- Reads are synchronous and update `mem_rdata` when `mem_rstrb` is asserted for a valid address.
- Memory words are initialized to zero; when `MEM_FILE` is non-empty, `$readmemh` loads the firmware image.
- The two least-significant address bits are discarded when forming the word index. This memory block does not generate an alignment exception; the testbench verifies that an unaligned address such as `0x00000002` selects the same word as `0x00000000`.

## 4. Peripheral Register Map

### GPIO

| Register | Local offset | Full address | Description |
|---|---:|---:|---|
| `GPIO_0` | `0x0` | `0x40000000` | 32-bit read/write output register. `leds[4:0]` are driven by `GPIO_0[4:0]`. |

The GPIO register supports byte-lane writes using `wstrb[3:0]`. A zero write strobe leaves the stored value unchanged. The register resets to zero. The GPIO read path returns the selected register value and asserts `rvalid` for the registered read request; the top-level CPU integration does not use `rvalid` as a variable-latency handshake.

### UART

| Register | Local offset | Full address | Field | Description |
|---|---:|---:|---|---|
| `U_DATA` | `0x0` | `0x50000000` | `DATA[7:0]` | Byte to transmit. The byte is written through byte lane 0 (`wstrb[0]`). |
| `U_STAT` | `0x4` | `0x50000004` | `READY[5]` | Read-only transmitter-ready status. Reset value is 1. |
| `U_STAT` | `0x4` | `0x50000004` | `TX_DONE[13]` | Sticky transmit-completion status, cleared by a read of `U_STAT`. A new completion event has priority over a simultaneous clear request. |
| `U_CTRL` | `0x8` | `0x50000008` | `START[9]` | Write-triggered transmit request. The bit is in byte lane 1, so the write must assert `wstrb[1]`. The START output is a one-cycle pulse, not a persistent control setting. |

### UART transmit sequence

1. Firmware polls `U_STAT.READY` until the transmitter can accept a byte.
2. Firmware writes the byte to `U_DATA`.
3. Firmware writes `U_CTRL.START` with byte lane 1 enabled (`wstrb[1]`).
4. The register block produces a one-cycle START request to the transmitter.
5. The transmitter sends the serial frame and returns to READY.
6. `uart_ip.v` detects the READY low-to-high transition and supplies a transmit-completion event to the status register.
7. `TX_DONE` remains set until software reads `U_STAT`; a new completion event wins over a simultaneous clear request.

The firmware uses READY to pace transmissions. It does not poll TX_DONE in the supplied application.

## 5. Firmware and Memory Layout

The firmware is in `firmware/` and is built for RV32I using the `riscv32-unknown-elf-` toolchain prefix.

| File | Responsibility |
|---|---|
| `firmware/main.c` | Sends `RISC-V SoC ready!\r\n` through UART TX, then continuously writes the five one-hot GPIO values `1`, `2`, `4`, `8`, and `16`. |
| `firmware/start.S` | Startup code that initializes the stack pointer, clears the BSS region, and calls `main`. |
| `firmware/sections.lds` | Linker script defining firmware and stack placement, with an assertion to prevent the linked program from overlapping the reserved stack region. |
| `firmware/Makefile` | Builds firmware outputs including the ELF, binary, HEX image, disassembly, and linker map. |
| `firmware/inc/` | C register definitions for GPIO and UART. |
| `firmware/makehex.py` | Converts the firmware binary to the fixed-size, little-endian 32-bit word format used by `$readmemh`; validates arguments and memory capacity and pads the image as required. |

### Memory layout

The on-chip memory contains 1,024 32-bit words (4 KiB). The linker layout reserves the lower 3 KiB for firmware and the upper 1 KiB for the stack.

| Region | Address range | Size | Purpose |
|---|---|---:|---|
| Firmware | `0x000–0xBFF` | 3 KiB | Program code and data. |
| Stack | `0xC00–0xFFF` | 1 KiB | Runtime stack. |

The startup code sets the stack pointer to `0x1000`, immediately above the 4 KiB memory window. The SoC memory instance loads `firmware/firmware.hex` by default. Run simulations from the repository root so this relative path resolves, or override the `MEM_FILE` parameter when using a different image/path.

### Firmware build flow

```text
C source + startup assembly + linker script
                    |
                    v
             RISC-V GCC toolchain
                    |
                    v
                ELF file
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
           RTL memory uses $readmemh
```

## 6. UART Transmitter

The project implements UART transmission only. A UART receiver and loopback path are not included.

The serial frame is **8N1**:

- One start bit (logic LOW).
- Eight data bits, transmitted least-significant bit first.
- One stop bit (logic HIGH).

### Configured and simulation-observed timing

| Item | Value |
|---|---:|
| Clock-frequency parameter | 100 MHz |
| Configured baud-rate parameter | 115,200 baud |
| RTL integer counter reload (`100,000,000 / 115,200`) | 868 |
| Testbench serial-bit sampling interval | 870 system-clock cycles per bit |

The RTL computes an integer counter reload value of 868 from its clock and baud-rate parameters. The standalone transmitter testbench samples the serial frame using an 870-cycle bit interval. These are RTL and simulation-test details, not a physical baud-rate measurement. No oscilloscope, FPGA, or board-level timing result is claimed.

### Transmitter verification

The standalone transmitter testbench sends `0xA5` and `0x3C`. It checks the start bit, all eight data bits, stop bit, READY behaviour, return to idle HIGH, and the observed bit timing. The UART IP integration testbench separately checks register programming/readback and two transmissions through the integrated peripheral path.

## 7. Verification

The repository contains eight self-checking simulation testbenches driven by `run_regression.sh`.

| Test | Testbench | Main verification scenarios |
|---|---|---|
| Address decoder | `tb_device_select.v` | 17 address checks covering the memory, GPIO, UART, and invalid address cases. |
| Memory | `tb_memory.sv` | Full-word writes, individual byte-lane writes, combined byte strobes, zero-strobe protection, invalid accesses, read-data retention, unaligned address selection, and simultaneous read/write behaviour. |
| GPIO | `tb_gpio.sv` | Reset, write/readback, byte-lane writes, zero strobe, invalid accesses, output retention, and consecutive reads. |
| UART transmitter | `tb_uart_tx.sv` | Standalone transmission of `0xA5` and `0x3C`, including serial-frame, READY, idle-state, and bit-timing checks. |
| UART START strobe | `tb_uart_start_strobe.sv` | Valid START request, pulse deassertion, disabled byte lane, wrong register address, and zero-data cases. |
| UART TX_DONE | `tb_uart_tx_done.sv` | Completion event, sticky status, clear-on-read behaviour, read-valid response, and simultaneous event/read priority. |
| UART IP integration | `tb_uart_ip.sv` | Register programming/readback, START strobe handling, invalid read behaviour, two UART transmissions, READY, and TX_DONE behaviour. |
| Full SoC integration | `tb_processor.v` | Executes firmware on the integrated processor; checks the exact 19-byte UART message `RISC-V SoC ready!\r\n`, the five one-hot GPIO outputs, and timeout behaviour. |

### Full-SoC verification

The full-SoC test runs the compiled firmware on the integrated processor. It checks the UART serial stream byte by byte and verifies that all five expected one-hot GPIO values appear in the expected sequence. This exercises the firmware-to-SoC path through instruction fetch, memory accesses, address decoding, peripheral register accesses, and UART serial transmission for the tested application.

The focused TX_DONE register test injects the internal completion-event input to isolate sticky-status and simultaneous-event/read priority behaviour. The UART IP integration test separately checks completion generated by actual transmitter activity.

### Regression script behaviour

`run_regression.sh`:

- Checks that required tools are available.
- Rebuilds the firmware.
- Validates the generated HEX image format and expected memory depth.
- Compiles and runs all eight testbenches.
- Checks each test's expected completion marker and scans simulation output for failure indicators.
- Checks selected VCD waveform outputs are generated.
- Collects generated logs and selected VCD files under `build/`.
- Returns a non-zero exit status if any test fails.

A successful run ends with:

```text
PASS: ALL REGRESSION TESTS SUCCESSFUL.
```

**Recorded result:** The latest recorded WSL regression run completed with **8/8 testbenches passing**. This is the result from the project's local simulation run; it is not a claim that simulations have been executed by GitHub itself.

## 8. Build and Run

### Prerequisites

- Icarus Verilog (`iverilog` and `vvp`).
- RISC-V GCC toolchain targeting RV32I (`riscv32-unknown-elf-gcc` and related binutils).
- Python 3.
- GNU Make.
- Bash.
- GTKWave for waveform inspection (optional for running the regression).

Configure `PATH` for your local installations. For the WSL development environment used for this project, the tools were installed under `$HOME/riscv/bin` and `$HOME/oss-cad-suite/bin`:

```bash
export PATH="$HOME/riscv/bin:$HOME/oss-cad-suite/bin:$PATH"
```

The regression script uses the `riscv32-unknown-elf-` tool prefix by default. To use another compatible prefix, set `CROSS_COMPILE` before invoking the script.

### Build firmware

From the repository root:

```bash
make -C firmware
```

### Run all eight RTL tests

From the repository root:

```bash
./run_regression.sh
```

The regression script rebuilds the firmware, so a separate firmware build is optional before the full regression. Running `make -C firmware` separately is useful when you want to inspect the generated firmware artifacts on their own.

### Inspect generated logs and waveforms

The script creates generated outputs under `build/`:

```bash
ls -lah build/logs/
ls -lah build/waves/
```

Example GTKWave command:

```bash
gtkwave build/waves/full_soc.vcd
```

The exact VCD files generated depend on which testbenches create waveform dumps. Generated binaries, logs, run directories, and VCD files under `build/` are excluded from source control by `.gitignore`; the permanent screenshot evidence is stored in `docs/waveforms/`.

## 9. GTKWave Screenshot Evidence

The `docs/waveforms/` directory contains 11 GTKWave screenshots captured to support inspection of reset, instruction fetch, peripheral register accesses, UART frames, TX_DONE behaviour, GPIO outputs, and firmware completion.

| Screenshot | What it illustrates |
|---|---|
| [01 – SoC reset and instruction fetch](docs/waveforms/01_soc_reset_and_instruction_fetch.png) | Reset release and CPU instruction-fetch activity. |
| [02 – SoC UART register access](docs/waveforms/02_soc_uart_register_access.png) | CPU accesses to UART memory-mapped registers. |
| [03 – SoC first UART frame](docs/waveforms/03_soc_uart_first_frame_R.png) | First character's serial transmission from the integrated SoC. |
| [04 – SoC GPIO output sequence](docs/waveforms/04_soc_gpio_output_sequence.png) | GPIO output transitions caused by firmware writes. |
| [05 – SoC firmware completion](docs/waveforms/05_soc_firmware_completion.png) | End of the expected full-SoC firmware activity. |
| [06 – UART IP register programming/readback](docs/waveforms/06_uart_ip_register_programming_and_readback.png) | UART register-level programming and readback. |
| [07 – UART IP first transmission](docs/waveforms/07_uart_ip_first_transmission_A5.png) | First UART IP transmission of `0xA5`. |
| [08 – UART TX_DONE clear on read](docs/waveforms/08_uart_ip_tx_done_clear_on_read.png) | TX_DONE status and its clear-on-read behaviour. |
| [09 – UART IP second transmission](docs/waveforms/09_uart_ip_second_transmission_A5.png) | Second UART IP transmission. |
| [10 – Standalone UART `0xA5`](docs/waveforms/10_uart_tx_standalone_A5_frame.png) | Standalone transmitter frame for `0xA5`. |
| [11 – Standalone UART `0x3C`](docs/waveforms/11_uart_tx_standalone_3C_frame.png) | Standalone transmitter frame for `0x3C`. |

Waveform screenshots are visual evidence for the specific simulations shown. The self-checking testbench results are the primary pass/fail evidence; screenshots alone do not prove behaviour outside the tested scenarios.

## 10. Design Decisions and Limitations

- **Existing CPU core:** FemtoRV32 Quark is integrated as an existing RV32I core. This project does not claim original CPU microarchitecture design.
- **Simulation-only scope:** No FPGA synthesis, pin constraints, bitstream generation, board programming, or physical LED test is included.
- **UART TX only:** A UART receiver and UART loopback path are not implemented.
- **Fixed-latency CPU integration:** The CPU's `mem_rbusy` and `mem_wbusy` inputs are tied low in `top.v`. The GPIO and UART `wready` and `rvalid` signals are not used as variable-latency backpressure/handshake inputs by the top-level CPU interface. The tested integration therefore relies on the implemented fixed-latency timing.
- **Reset behaviour:** The UART transmitter READY output, the wrapper's previous-READY sampling register, and the registered READY status field have reset assignments in the current RTL. The testbenches cover reset behaviour at block level; a dedicated reset-during-active-transmission recovery scenario would be useful additional verification.
- **UART timing:** The testbench checks a cycle interval. No physical baud-rate measurement or hardware timing result is claimed.
- **Verification scope:** The eight testbenches cover the directed and integration scenarios listed above. They are not a UVM environment, formal verification, or proof of all possible input sequences.
- **No physical performance claims:** No synthesis area, maximum clock frequency, power, or hardware timing results are claimed.

## 11. Project Structure

```text
.
├── src/                             # Processor, memory, decoder, and peripheral RTL
├── firmware/                        # C firmware, startup assembly, linker script, and build files
├── docs/
│   └── waveforms/                   # 11 GTKWave screenshots
├── LICENSES/                        # Third-party notices and applicable license texts
├── tb_device_select.v               # Address decoder testbench
├── tb_memory.sv                     # Memory testbench
├── tb_gpio.sv                       # GPIO testbench
├── tb_uart_tx.sv                    # Standalone UART transmitter testbench
├── tb_uart_start_strobe.sv          # UART START strobe testbench
├── tb_uart_tx_done.sv               # UART TX_DONE register testbench
├── tb_uart_ip.sv                    # UART IP integration testbench
├── tb_processor.v                   # Full-SoC firmware testbench
├── run_regression.sh                # Automated eight-test regression
└── .gitignore                       # Excludes generated build and simulation outputs
```

The regression script creates generated binaries, logs, run directories, and selected VCD waveforms under `build/`.

## 12. Third-Party Software and Source Acknowledgements

This project incorporates or is based on third-party designs, generated IP, and course-provided starter material. See [`LICENSES/THIRD_PARTY_NOTICES.md`](LICENSES/THIRD_PARTY_NOTICES.md) and the license texts in `LICENSES/` for the notices recorded for:

- **FemtoRV32 Quark processor core:** Bruno Levy and Matthias Koch; BSD 3-Clause license text is included in `LICENSES/BSD-3-Clause-FemtoRV.txt`.
- **CoreScore UART transmitter:** Olof Kindgren; Apache License 2.0 text is included in `LICENSES/Apache-2.0.txt`.
- **Corsair register-map generator:** Corsair v1.0.4 was used to generate the GPIO/UART register-interface RTL and C register-definition headers; its upstream project is acknowledged in `LICENSES/THIRD_PARTY_NOTICES.md`.
- **Course-provided SoC material:** The project was developed while following the Udemy course *Building a RISC-V SoC from Scratch!* by Mohamed Nasser, Abdulaziz El-Safty, and Ramy Rabie.

**Redistribution note:** Attribution is not the same as permission to redistribute copyrighted course material. Confirm the course provider's applicable terms and obtain any required permission for course-provided files before redistributing them publicly. This notice does not grant additional redistribution rights. Also check the terms for every third-party component before redistribution.

No blanket open-source license is applied to the complete repository by this README. Do not add a repository-wide license unless the rights to every included component have been checked and the project owner has selected an appropriate license.

## 13. Possible Future Improvements

These are potential extensions, not features claimed as already implemented:

1. Add a dedicated reset-recovery test that asserts reset during an active UART transmission and verifies return to a known idle/READY state.
2. Define and implement a complete ready/valid or wait-state handshake if variable-latency peripherals are introduced.
3. Add broader constrained-random testing, assertions, and functional coverage.
4. Add a UART receiver and loopback verification if the project scope is expanded.
5. Add lint, synthesis, and formal checks; pursue FPGA validation only when a supported target board and constraints are available.

## 14. Project Summary for a Resume

**Custom RISC-V SoC with Memory-Mapped GPIO and UART TX**

Integrated an existing FemtoRV32 Quark RV32I processor with on-chip memory, memory-mapped GPIO, and a UART TX peripheral. Developed bare-metal C firmware and worked with peripheral register interfaces; developed and extended self-checking SystemVerilog testbenches for block-level, peripheral-level, and full-SoC verification. Automated an eight-test Icarus Verilog regression and analysed simulation waveforms using GTKWave.

Only include claims that can be explained and demonstrated from the source code and test results. Do not claim FPGA implementation or that the FemtoRV32 CPU was designed from scratch.
