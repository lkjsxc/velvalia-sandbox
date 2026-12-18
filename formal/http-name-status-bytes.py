"""Check the status construction in a pair of ordinary x86-64 probe ELFs."""

from pathlib import Path
import struct
import sys


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def executable_segment(image):
    ident, kind, machine, version, entry, phoff, _, _, _, phsize, count, *_ = (
        struct.unpack_from("<16sHHIQQQIHHHHHH", image)
    )
    require(ident[:7] == b"\x7fELF\x02\x01\x01" and (kind, machine, version) == (2, 62, 1),
            "expected little-endian ELF64 x86-64 executable")
    require(phsize == 56 and phoff + count * phsize <= len(image), "invalid program headers")
    loads = []
    for i in range(count):
        tag, flags, offset, address, _, file_size, mem_size, _ = struct.unpack_from(
            "<IIQQQQQQ", image, phoff + i * phsize
        )
        require(tag not in (2, 3), "dynamic ELF")
        if tag == 1:
            require(file_size <= mem_size and offset + file_size <= len(image), "invalid load")
            loads.append((flags, offset, address, file_size, mem_size))
    text = [segment for segment in loads if segment[0] & 1]
    require(len(text) == 1 and text[0][0] == 5, "expected one read-execute load")
    _, offset, address, size, mem = text[0]
    require(address <= entry < address + size, "entry outside executable bytes")
    for flags, other_offset, other_address, other_size, other_mem in loads:
        if flags & 2:
            require(other_address + other_mem <= address or address + mem <= other_address,
                    "writable executable address alias")
            require(other_offset + other_size <= offset or offset + size <= other_offset,
                    "writable executable file alias")
    return offset, offset + size, address - offset


def check(original, changed):
    require(len(original) == len(changed), "ELF extents differ")
    differences = (i for i, (a, b) in enumerate(zip(original, changed)) if a != b)
    immediate = next(differences, None)
    require(immediate is not None and next(differences, None) is None,
            "expected one changed byte for the selected IR literal")
    first, end, bias = executable_segment(original)
    # Starting at the direct call, its boolean result is narrowed, inverted
    # and tested. The false classifier result falls through to the 400.
    post_call = bytes.fromhex("49 89 c0 45 0f b6 c0 b9 01 00 00 00 49 31 c8 "
                              "45 0f b6 c0 4c 89 c0 48 85 c0 0f 84")
    call = immediate - 1 - 4 - len(post_call) - 5
    cursor = call
    require(first <= call < end, "call outside executable load")

    def take(pattern):
        nonlocal cursor
        require(original[cursor:cursor + len(pattern)] == pattern,
                f"unexpected instruction at file offset {cursor}")
        cursor += len(pattern)

    def disp():
        nonlocal cursor
        value, = struct.unpack_from("<i", original, cursor)
        cursor += 4
        return value

    def target():
        delta = disp()
        return cursor + delta

    take(b"\xe8")
    callee = target()
    take(post_call)
    accepted = target()
    take(b"\xb8")
    require(cursor == immediate and changed[cursor:cursor + 4] == struct.pack("<I", 422),
            "paired literal differs from 422")
    take(struct.pack("<I", 400))
    take(bytes.fromhex("66 89 85"))  # mov word [rbp+spill], ax
    spill = disp()
    take(bytes.fromhex("b8 01 00 00 00 48 89 85"))  # variant tag 1
    result = disp()
    take(bytes.fromhex("48 8d bd"))
    require(disp() == result, "tag and payload have different aggregate bases")
    take(bytes.fromhex("48 8d 7f 08 0f b7 85"))
    require(disp() == spill, "payload loaded from another status slot")
    take(bytes.fromhex("66 89 07"))  # mov word [rdi], ax
    require(cursor <= end, "status construction outside executable load")
    require(spill + 2 <= result or result + 10 <= spill, "overlapping result and status spill")
    require(first <= callee < end and cursor <= accepted < end, "unexpected control targets")
    print(f"call=0x{call+bias:x} target=0x{callee+bias:x} accepted=0x{accepted+bias:x} "
          f"status-immediate-file={immediate} tag-base=rbp{result:+d} payload-offset=8 "
          f"status-spill=rbp{spill:+d}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: http-name-status-bytes.py PRODUCTION_ELF CHANGED_STATUS_ELF")
    try:
        check(Path(sys.argv[1]).read_bytes(), Path(sys.argv[2]).read_bytes())
    except (ValueError, OSError, struct.error) as error:
        sys.exit(str(error))
