# Removes metadata from PNG files in place: EXIF, XMP, text and the like. Keeps the image and its colour chunks.
import struct
import sys

KEEP = {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND", b"sRGB", b"gAMA", b"cHRM", b"iCCP"}

for path in sys.argv[1:]:
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit(f"{path}: not a PNG")
    out, i = [data[:8]], 8
    while i < len(data):
        length, kind = struct.unpack(">I4s", data[i:i + 8])
        if kind in KEEP:
            out.append(data[i:i + 12 + length])
        i += 12 + length
    open(path, "wb").write(b"".join(out))
