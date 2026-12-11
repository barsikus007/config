import itertools
import struct
import sys
from pathlib import Path

MIB = 1 << 20


def make_srat():
    body = bytearray(struct.pack("<IQ", 1, 0))

    # all ROG14 CPUs belong to the slow node so default allocations start there
    for apic_id in range(16):
        body += struct.pack("<BBBBIB3xI", 0, 16, 0, apic_id, 1, 0, 0)

    # bandwidth doubles at 25.25 GiB on this 8+32 GiB configuration
    boundaries = (0, 25 * 1024 + 256, 44 * 1024)
    for node, (start, end) in enumerate(itertools.pairwise(boundaries)):
        body += struct.pack("<BBIHQQIIQ", 1, 40, node, 0, start * MIB, (end - start) * MIB, 0, 1, 0)

    header = struct.Struct("<4sIBB6s8sI4sI")
    table = bytearray(header.pack(b"SRAT", header.size + len(body), 3, 0, b"ASUS  ", b"ROG14   ", 1, b"ROG ", 1))
    table += body
    table[9] = (-sum(table)) & 0xFF
    return table


if __name__ == "__main__":
    Path(sys.argv[1]).write_bytes(make_srat())
