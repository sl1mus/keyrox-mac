#!/usr/bin/env python3
"""Read only selected, bounded SFNT metadata. Never install or execute a font."""
import hashlib
import pathlib
import struct
import sys
import json

def inspect(path):
    data = pathlib.Path(path).read_bytes()
    if len(data) < 12 or len(data) > 16 * 1024 * 1024:
        raise ValueError("unsupported font size")
    n = struct.unpack_from(">H", data, 4)[0]
    if n > 256 or 12 + n * 16 > len(data):
        raise ValueError("invalid table count")
    for pos in range(12, 12 + n * 16, 16):
        tag, _, off, size = struct.unpack_from(">4sIII", data, pos)
        if tag != b"name":
            continue
        if size < 6 or off + size > len(data):
            raise ValueError("invalid name table")
        _, count, string_off = struct.unpack_from(">HHH", data, off)
        if 6 + 12 * count > size or string_off > size:
            raise ValueError("invalid name record count")
        entries = []
        for i in range(count):
            platform, _, lang, name, length, start = struct.unpack_from(">HHHHHH", data, off + 6 + i * 12)
            if name not in (0, 1, 2, 5, 8, 9, 13, 14) or platform not in (0, 3):
                continue
            if string_off + start + length > size or length > 4096:
                raise ValueError("invalid name string")
            value = data[off + string_off + start:off + string_off + start + length].decode("utf-16-be", errors="replace")
            row = {"name_id": name, "value": value}
            if row not in entries:
                entries.append(row)
        print("FONT_METADATA", json.dumps({"sha256": hashlib.sha256(data).hexdigest(), "records": entries}, ensure_ascii=True))
        return
    raise ValueError("name table unavailable")

if __name__ == "__main__":
    try:
        inspect(sys.argv[1])
    except (OSError, ValueError, struct.error, IndexError):
        print("FONT_METADATA unavailable")
        sys.exit(1)
