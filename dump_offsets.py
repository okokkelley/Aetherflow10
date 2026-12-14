#!/usr/bin/env python3
import sys
import struct
import re
from pathlib import Path

def parse_macho_sections(data: bytes):
    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != 0xFEEDFACF:
        raise ValueError(f"Not a 64-bit Mach-O binary (magic={hex(magic)})")
    ncmds = struct.unpack_from("<I", data, 16)[0]
    offset = 32
    sections = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, offset)
        if cmd == 0x19:
            segname = data[offset+8:offset+24].split(b"\x00", 1)[0].decode("utf-8", "ignore")
            nsects = struct.unpack_from("<I", data, offset+64)[0]
            sect_off = offset + 72
            for _ in range(nsects):
                sectname = data[sect_off:sect_off+16].split(b"\x00", 1)[0].decode("utf-8", "ignore")
                addr, size, fileoff = struct.unpack_from("<QQI", data, sect_off+32)
                sections.append((segname, sectname, addr, size, fileoff))
                sect_off += 80
        offset += cmdsize
    return sections

def find_string_va(data: bytes, sections, needle: bytes):
    for seg, sect, addr, size, fileoff in sections:
        blob = data[fileoff:fileoff+size]
        idx = blob.find(needle)
        if idx != -1:
            return addr + idx
    return None

def find_adrp_add_xrefs(data: bytes, text_sect, target_va: int):
    _, _, text_va, text_size, text_off = text_sect
    hits = []
    for pos in range(0, text_size - 8, 4):
        pc = text_va + pos
        inst0, inst1 = struct.unpack_from("<II", data, text_off + pos)
        if (inst0 & 0x9F000000) != 0x90000000:
            continue
        immlo = (inst0 >> 29) & 0x3
        immhi = (inst0 >> 5) & 0x7FFFF
        imm = (immhi << 2) | immlo
        if imm & (1 << 20):
            imm -= (1 << 21)
        page = (pc & ~0xFFF) + (imm << 12)
        if (inst1 & 0xFFC00000) == 0x91000000:
            shift = (inst1 >> 22) & 0x3
            imm12 = ((inst1 >> 10) & 0xFFF) << (12 if shift == 1 else 0)
            if page + imm12 == target_va:
                hits.append(pc)
    return hits

def find_func_prologue(data: bytes, text_sect, xref_pc: int):
    _, _, text_va, _, text_off = text_sect
    rel = xref_pc - text_va
    for back in range(0, 0x800, 4):
        pos = rel - back
        if pos < 0:
            break
        inst = struct.unpack_from("<I", data, text_off + pos)[0]
        if (inst & 0xFFC07FFF) == 0xA9807BFD:
            return text_va + pos
    return xref_pc

def main():
    if len(sys.argv) < 2:
        print("Usage: python3 dump_offsets.py /path/to/RobloxPlayer")
        sys.exit(1)

    bin_path = Path(sys.argv[1])
    data = bin_path.read_bytes()
    sections = parse_macho_sections(data)
    text_sect = next(s for s in sections if s[0] == "__TEXT" and s[1] == "__text")

    anchors = {
        "task_scheduler_singleton": b"WaitingHybridScriptsJob\x00",
        "script_context_get_state": b"ScriptContext::getGlobalState\x00",
        "rbx_luau_load":            b"attempt to load bytecode\x00",
        "rbx_task_defer":           b"task.defer\x00",
    }

    resolved = {}
    for name, needle in anchors.items():
        str_va = find_string_va(data, sections, needle)
        if not str_va:
            print(f"[WARN] Anchor string not found for {name}")
            resolved[name] = 0
            continue
        xrefs = find_adrp_add_xrefs(data, text_sect, str_va)
        if not xrefs:
            print(f"[WARN] No ADRP+ADD xref found for {name} (str @ {hex(str_va)})")
            resolved[name] = 0
            continue
        func_va = find_func_prologue(data, text_sect, xrefs[0])
        resolved[name] = func_va
        print(f"[OK] {name} = {hex(func_va)}")

    offsets_hpp = Path(__file__).resolve().parent.parent / "include" / "offsets.hpp"
    src = offsets_hpp.read_text(encoding="utf-8")
    for key, val in resolved.items():
        if val:
            src = re.sub(rf"({key}\s*=\s*)0x[0-9a-fA-F]+", rf"\g<1>{hex(val)}", src)
    offsets_hpp.write_text(src, encoding="utf-8")
    print(f"[DONE] Updated {offsets_hpp}")

if __name__ == "__main__":
    main()
