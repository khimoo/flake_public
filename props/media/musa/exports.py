from pathlib import Path
import hashlib
import struct
import sys

import pefile

src = Path(sys.argv[1])
if (
    hashlib.sha256(src.read_bytes()).hexdigest()
    != "e4d3f8b8807b53f9e4aba2bcee5dd6ac8c9680c2c46f3d6816c8045a1503aab2"
):
    raise ValueError("Unsupported Wine kernel32 layout")
p = pefile.PE(str(src))
b = bytearray(src.read_bytes())
exp = p.DIRECTORY_ENTRY_EXPORT.struct


def append(section, data):
    s = next(s for s in p.sections if s.Name.rstrip(b"\0") == section)
    start = s.PointerToRawData + s.Misc_VirtualSize
    assert s.Misc_VirtualSize + len(data) <= s.SizeOfRawData and not any(
        b[start : start + len(data)]
    )
    rva = s.VirtualAddress + s.Misc_VirtualSize
    b[start : start + len(data)] = data
    s.Misc_VirtualSize += len(data)
    struct.pack_into("<I", b, s.get_file_offset() + 8, s.Misc_VirtualSize)
    return rva


def array(rva, n, t):
    return list(struct.unpack_from(f"<{n}{t}", b, p.get_offset_from_rva(rva)))


func = array(exp.AddressOfFunctions, exp.NumberOfFunctions, "I")
names = array(exp.AddressOfNames, exp.NumberOfNames, "I")
ords = array(exp.AddressOfNameOrdinals, exp.NumberOfNames, "H")
keys = [p.get_string_at_rva(r) for r in names]
forwarded = [
    b"GetProcessDefaultCpuSets",
    b"PssCaptureSnapshot",
    b"PssFreeSnapshot",
    b"PssWalkSnapshot",
    b"PssWalkMarkerCreate",
    b"PssWalkMarkerFree",
]
for name in forwarded:
    target = append(b".edata", b"musacompat." + name + b"\0")
    if name in keys:
        func[ords[keys.index(name)]] = target
    else:
        idx = sum(k < name for k in keys)
        names.insert(idx, append(b".edata", name + b"\0"))
        ords.insert(idx, len(func))
        keys.insert(idx, name)
        func.append(target)
pos = p.get_offset_from_rva(exp.AddressOfFunctions)
layout = f"<{len(func)}I{len(names)}I{len(ords)}H"
for i, rva in enumerate(names):
    if p.get_offset_from_rva(rva) < pos + struct.calcsize(layout):
        names[i] = append(b".edata", keys[i] + b"\0")
data = struct.pack(layout, *func, *names, *ords)
struct.pack_into(
    "<I",
    b,
    exp.get_file_offset() + 12,
    append(b".edata", p.get_string_at_rva(exp.Name) + b"\0"),
)
b[pos : pos + len(data)] = data
struct.pack_into(
    "<5I",
    b,
    exp.get_file_offset() + 20,
    len(func),
    len(names),
    exp.AddressOfFunctions,
    exp.AddressOfFunctions + 4 * len(func),
    exp.AddressOfFunctions + 4 * (len(func) + len(names)),
)
ed = next(s for s in p.sections if s.Name.startswith(b".edata"))
struct.pack_into(
    "<I",
    b,
    p.OPTIONAL_HEADER.DATA_DIRECTORY[0].get_file_offset() + 4,
    ed.Misc_VirtualSize,
)
src.write_bytes(b)
q = pefile.PE(str(src))


def exports(x):
    return {
        s.name: (s.address, s.ordinal, s.forwarder)
        for s in x.DIRECTORY_ENTRY_EXPORT.symbols
    }


old, new = exports(p), exports(q)
assert all(new[k] == v for k, v in old.items() if k not in forwarded)
assert all(new[k][2] == b"musacompat." + k for k in forwarded)
