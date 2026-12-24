#!/usr/bin/env python3
"""Convert a little-endian binary image into 32-bit $readmemh words."""
import sys

def main() -> None:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} <in.bin> <out.hex>", file=sys.stderr)
        sys.exit(2)
    data = open(sys.argv[1], "rb").read()
    if len(data) % 4:
        data += b"\x00" * (4 - (len(data) % 4))
    with open(sys.argv[2], "w", encoding="ascii") as out:
        for i in range(0, len(data), 4):
            word = int.from_bytes(data[i : i + 4], "little")
            out.write(f"{word:08x}\n")

if __name__ == "__main__":
    main()
