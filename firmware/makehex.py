#!/usr/bin/env python3
#
# This is free and unencumbered software released into the public domain.
#
# Anyone is free to copy, modify, publish, use, compile, sell, or
# distribute this software, either in source code form or as a compiled
# binary, for any purpose, commercial or non-commercial, and by any
# means.


import sys
from pathlib import Path


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(
            "Usage: python3 makehex.py INPUT_BINARY NWORDS"
        )

    binary_path = Path(sys.argv[1])

    try:
        nwords = int(sys.argv[2])
    except ValueError:
        raise SystemExit("Error: NWORDS must be a positive integer.")

    if nwords <= 0:
        raise SystemExit("Error: NWORDS must be greater than zero.")

    if not binary_path.is_file():
        raise SystemExit(
            f"Error: Input binary file not found: {binary_path}"
        )

    data = binary_path.read_bytes()
    capacity_bytes = nwords * 4

    if len(data) > capacity_bytes:
        raise SystemExit(
            f"Error: Binary image is {len(data)} bytes, "
            f"but memory capacity is {capacity_bytes} bytes."
        )

    # Pad the binary image to a complete 32-bit word.
    padding = (-len(data)) % 4
    data += bytes(padding)

    # Emit exactly NWORDS little-endian 32-bit words.
    for index in range(nwords):
        chunk = data[index * 4:index * 4 + 4]
        chunk = chunk.ljust(4, b"\x00")

        word = int.from_bytes(chunk, byteorder="little")
        print(f"{word:08x}")


if __name__ == "__main__":
    main()
