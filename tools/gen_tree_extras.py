#!/usr/bin/env python3
"""Generate binary fixtures that cannot be hand-edited: NUL-byte binary,
CRLF file, and a very-long-line file. Writes into each tree dir given.
Stdlib only. Runs during `docker build` (root, network irrelevant)."""
import os
import sys


def main(dirs):
    bindat = b"hello\x00world\nsecond hello\x00line\n"
    crlf = b"crlf line one\r\ncrlf line two\r\nplain line\r\n"
    longline = b"A" * 4000 + b"needle" + b"B" * 4000 + b"\n"
    for d in dirs:
        with open(os.path.join(d, "bin.dat"), "wb") as f:
            f.write(bindat)
        with open(os.path.join(d, "crlf.txt"), "wb") as f:
            f.write(crlf)
        with open(os.path.join(d, "long.txt"), "wb") as f:
            f.write(longline)
    print("GENERATED_FIXTURES_OK bin.dat crlf.txt long.txt -> %s" % dirs)


if __name__ == "__main__":
    main(sys.argv[1:])
