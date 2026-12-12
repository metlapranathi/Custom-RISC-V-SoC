# Third-Party Notices

This project incorporates or is based on third-party hardware designs
and generated IP. Their original authors and applicable license terms
must be respected.

## 1. CoreScore UART Transmitter

- Original author: Olof Kindgren
- Upstream project: https://github.com/olofk/corescore
- Referenced source:
  https://github.com/olofk/corescore/blob/master/rtl/corescore_emitter_uart.v
- Upstream license: Apache License, Version 2.0
- License text: Apache-2.0.txt

The UART transmitter in `src/uart_tx.v` is based on the
CoreScore UART transmitter design. The original author and upstream
source are acknowledged in the source file.

## 2. FemtoRV32 Quark RISC-V CPU

- Authors: Bruno Levy and Matthias Koch
- Upstream project: https://github.com/BrunoLevy/learn-fpga/tree/master/FemtoRV
- Source file in this project: `src/femtorv32_quark.v`

The CPU core is an existing FemtoRV32 Quark RV32I implementation.
This project integrates the core into a custom SoC; it does not claim
independent authorship of the CPU core.

- Upstream license: BSD 3-Clause
- License text: BSD-3-Clause-FemtoRV.txt

The upstream copyright notice and license conditions are preserved in the
license file above.

## 3. Course-Provided SoC Material

This project was developed using source material supplied with the
Udemy course "Building a RISC-V SoC From Scratch!" by Mohamed Nasser,
Abdulaziz El-Safty, and Ramy Rabie.

The course-provided material is acknowledged as the starting point.
The project documentation identifies the learner's subsequent
integration, modifications, testing, and verification work.

Redistribution rights for course-provided source material are subject
to the course provider's applicable terms and any separate permission.
This notice does not grant additional redistribution rights.

## 4. Corsair Register Map Generator

- Tool: Corsair v1.0.4
- Author/maintainer: esynr3z
- Upstream project: https://github.com/esynr3z/corsair
- Tool license: MIT License
- Upstream license: https://github.com/esynr3z/corsair/blob/master/LICENSE.txt

Corsair was used to generate the GPIO and UART register-interface
RTL files and C register-definition headers:

- `src/gpio_ip.v`
- `src/regs_uart.v`
- `firmware/inc/gpio_regs.h`
- `firmware/inc/uart_regs.h`

These generated files identify Corsair v1.0.4 in their source headers.

The MIT license reference above applies to the Corsair generator.
It is not a blanket license for this SoC project or a claim that
all generated output is independently licensed under MIT.
