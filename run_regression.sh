
#!/usr/bin/env bash

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
BIN_DIR="$BUILD_DIR/bin"
LOG_DIR="$BUILD_DIR/logs"
WAVE_DIR="$BUILD_DIR/waves"
RUN_DIR="$BUILD_DIR/runs"

CROSS_COMPILE="${CROSS_COMPILE:-riscv32-unknown-elf-}"

# Start with clean outputs so this run contains only fresh results.
rm -rf "$BIN_DIR" "$LOG_DIR" "$WAVE_DIR" "$RUN_DIR"
mkdir -p "$BIN_DIR" "$LOG_DIR" "$WAVE_DIR" "$RUN_DIR"

# Remove stale waveforms generated in the project root.
rm -f "$ROOT_DIR/tb_processor.vcd" \
      "$ROOT_DIR/tb_uart_ip.vcd" \
      "$ROOT_DIR/tb_uart_tx.vcd"
PASS_COUNT=0
FAIL_COUNT=0
RESULTS=()

cd "$ROOT_DIR" || exit 1

echo "=========================================="
echo "       RISC-V SoC Regression Suite"
echo "=========================================="

echo
echo "[BUILD] Checking required tools..."

for tool in iverilog vvp python3 make; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: Required tool not found: $tool"
        exit 1
    fi
done

for tool in gcc objdump objcopy; do
    if ! command -v "${CROSS_COMPILE}${tool}" >/dev/null 2>&1; then
        echo "ERROR: RISC-V tool not found: ${CROSS_COMPILE}${tool}"
        echo "Set CROSS_COMPILE to your RISC-V toolchain prefix."
        exit 1
    fi
done

echo "PASS: Required tools found."

echo
echo "[BUILD] Rebuilding firmware..."

if ! make -C firmware clean; then
    echo "FAIL: Firmware cleanup failed."
    exit 1
fi

if ! make -C firmware CROSS_COMPILE="$CROSS_COMPILE"; then
    echo "FAIL: Firmware build failed."
    exit 1
fi

if [[ ! -s firmware/firmware.hex ]]; then
    echo "FAIL: Firmware HEX file was not generated."
    exit 1
fi

echo "[BUILD] Validating firmware HEX format..."

if ! python3 - firmware/firmware.hex <<'PYHEX'
import re
import sys
from pathlib import Path

hex_file = Path(sys.argv[1])
lines = hex_file.read_text().splitlines()

if len(lines) != 1024:
    raise SystemExit(
        f"FAIL: Expected 1024 HEX words, found {len(lines)}."
    )

if not all(re.fullmatch(r"[0-9a-fA-F]{8}", line) for line in lines):
    raise SystemExit(
        "FAIL: HEX file contains an invalid or incorrectly sized word."
    )

print("PASS: HEX contains exactly 1024 valid 32-bit words.")
PYHEX
then
    echo "FAIL: Firmware HEX validation failed."
    exit 1
fi

echo "PASS: Firmware built successfully."

run_test() {
    local name="$1"
    local top="$2"
    local run_cwd="$3"
    local expected_pass="$4"
    shift 4

    local executable="$BIN_DIR/${name}.vvp"
    local compile_log="$LOG_DIR/${name}_compile.log"
    local run_log="$LOG_DIR/${name}_run.log"
    local test_run_dir="$RUN_DIR/$name"

    mkdir -p "$test_run_dir"

    echo
    echo "------------------------------------------"
    echo "[TEST] $name"
    echo "------------------------------------------"

    if ! iverilog -g2012 -s "$top" \
        -o "$executable" "$@" >"$compile_log" 2>&1; then

        cat "$compile_log"
        echo "FAIL: $name compilation failed."

        RESULTS+=("$name: FAIL (compile)")
        FAIL_COUNT=$((FAIL_COUNT + 1))
        return
    fi

    if ! (cd "$run_cwd" && vvp "$executable") \
        >"$run_log" 2>&1; then

        cat "$run_log"
        echo "FAIL: $name simulation exited with an error."

        RESULTS+=("$name: FAIL (simulation)")
        FAIL_COUNT=$((FAIL_COUNT + 1))
        return
    fi

    cat "$run_log"

    if grep -Eq '(^|[[:space:]])(FAIL|ERROR|FATAL):' "$run_log"; then
        echo "FAIL: Failure message detected in $name."

        RESULTS+=("$name: FAIL (test assertion)")
        FAIL_COUNT=$((FAIL_COUNT + 1))
        return
    fi

    if ! grep -Fq "$expected_pass" "$run_log"; then
        echo "FAIL: Expected completion message not found in $name."
        echo "Expected: $expected_pass"

        RESULTS+=("$name: FAIL (missing completion message)")
        FAIL_COUNT=$((FAIL_COUNT + 1))
        return
    fi

    local expected_waveform=""

    case "$name" in
        uart_tx)
            expected_waveform="tb_uart_tx.vcd"
            ;;
        uart_ip)
            expected_waveform="tb_uart_ip.vcd"
            ;;
        full_soc)
            expected_waveform="tb_processor.vcd"
            ;;
    esac

    if [[ -n "$expected_waveform" ]]; then
        if [[ ! -s "$run_cwd/$expected_waveform" ]]; then
            echo "FAIL: Expected waveform not generated: $expected_waveform"
            RESULTS+=("$name: FAIL (missing waveform)")
            FAIL_COUNT=$((FAIL_COUNT + 1))
            return
        fi

        mv "$run_cwd/$expected_waveform" "$WAVE_DIR/${name}.vcd"
    fi

    echo "PASS: $name"

    RESULTS+=("$name: PASS")
    PASS_COUNT=$((PASS_COUNT + 1))
}

# ----------------------------------------------------------
# 1. Address decoder
# ----------------------------------------------------------

run_test device_select tb_device_select \
    "$RUN_DIR/device_select" \
    "PASS: All decoder tests successful." \
    src/device_select.v \
    tb_device_select.v

# ----------------------------------------------------------
# 2. Memory
# ----------------------------------------------------------

run_test memory tb_memory \
    "$RUN_DIR/memory" \
    "PASS: All memory tests successful." \
    src/Memory.v \
    tb_memory.sv

# ----------------------------------------------------------
# 3. GPIO peripheral
# ----------------------------------------------------------

run_test gpio tb_gpio \
    "$RUN_DIR/gpio" \
    "PASS: GPIO verification successful." \
    src/gpio_ip.v \
    tb_gpio.sv

# ----------------------------------------------------------
# 4. UART transmitter
# ----------------------------------------------------------

run_test uart_tx tb_uart_tx \
    "$RUN_DIR/uart_tx" \
    "PASS: UART transmitter test completed" \
    src/uart_tx.v \
    tb_uart_tx.sv

# ----------------------------------------------------------
# 5. UART START strobe
# ----------------------------------------------------------

run_test uart_start_strobe tb_uart_start_strobe \
    "$RUN_DIR/uart_start_strobe" \
    "PASS: START strobe verification successful" \
    src/uart_ip.v \
    src/regs_uart.v \
    src/uart_tx.v \
    tb_uart_start_strobe.sv

# ----------------------------------------------------------
# 6. UART TX_DONE status
# ----------------------------------------------------------

run_test uart_tx_done tb_uart_tx_done \
    "$RUN_DIR/uart_tx_done" \
    "PASS: All TX_DONE tests completed successfully" \
    src/uart_ip.v \
    src/regs_uart.v \
    src/uart_tx.v \
    tb_uart_tx_done.sv

# ----------------------------------------------------------
# 7. UART IP integration
# ----------------------------------------------------------

run_test uart_ip tb_uart_ip \
    "$RUN_DIR/uart_ip" \
    "PASS: UART IP integration test completed" \
    src/uart_ip.v \
    src/regs_uart.v \
    src/uart_tx.v \
    tb_uart_ip.sv

# ----------------------------------------------------------
# 8. Complete RISC-V SoC
# ----------------------------------------------------------

run_test full_soc tb_processor \
    "$ROOT_DIR" \
    "PASS: UART message and GPIO verification successful." \
    src/Memory.v \
    src/device_select.v \
    src/femtorv32_quark.v \
    src/gpio_ip.v \
    src/uart_ip.v \
    src/regs_uart.v \
    src/uart_tx.v \
    src/top.v \
    tb_processor.v

# ----------------------------------------------------------
# Final regression summary
# ----------------------------------------------------------

echo
echo "=========================================="
echo "           REGRESSION SUMMARY"
echo "=========================================="

for result in "${RESULTS[@]}"; do
    echo "$result"
done

echo "------------------------------------------"
echo "Tests passed : $PASS_COUNT"
echo "Tests failed : $FAIL_COUNT"
echo "------------------------------------------"

echo
echo "Logs       : $LOG_DIR"
echo "Waveforms  : $WAVE_DIR"
echo "Executables: $BIN_DIR"
echo "=========================================="

if [[ "$FAIL_COUNT" -eq 0 ]]; then
    echo "PASS: ALL REGRESSION TESTS SUCCESSFUL."
    exit 0
else
    echo "FAIL: REGRESSION FAILED."
    exit 1
fi
