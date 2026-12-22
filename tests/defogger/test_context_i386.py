"""Independent stripped PE32 oracle for i386 function-context expansion (#282)."""
from pathlib import Path
import json
import os
import re
import shutil
import struct
import subprocess as sp
import tempfile

ROOT = Path(__file__).resolve().parents[2]
DEFOGGER = os.environ.get("DEFOGGER", str(ROOT / "defogger"))
REQUIRED = ("clang++", "lld-link", "llvm-objdump", "llvm-readobj")
missing = [tool for tool in REQUIRED if not shutil.which(tool)]
if missing:
    if os.environ.get("CI_GROUP") == "core":
        raise SystemExit("core CI requires " + ", ".join(missing))
    print("SKIP: unavailable i386 PE fixture tool: " + ", ".join(missing))
    raise SystemExit(0)
if not Path(DEFOGGER).is_file():
    raise SystemExit("defogger binary not found: " + DEFOGGER)


def run(*args):
    return sp.check_output(args, text=True, timeout=30)


def query(*args):
    return json.loads(run(DEFOGGER, *args))


SOURCE = r'''extern "C" int _fltused = 0x9875;

extern "C" __declspec(dllexport) double fp_getter(float *p) {
    return static_cast<double>(*p);
}

extern "C" __declspec(dllexport) int indirect_call(
    int (__cdecl *fn)(int), int x) {
    return fn(x) + 7;
}

extern "C" __declspec(noinline) int sink(int x, int bias) {
    return (x * 17 + bias) ^ (x >> 2);
}

extern "C" __declspec(dllexport) int switch_jump(int x) {
    int y;
    switch (x) {
        case 0: y = sink(x, 11); break;
        case 1: y = sink(x, 23); break;
        case 2: y = sink(x, 37); break;
        case 3: y = sink(x, 41); break;
        case 4: y = sink(x, 53); break;
        case 5: y = sink(x, 67); break;
        case 6: y = sink(x, 79); break;
        case 7: y = sink(x, 83); break;
        default: y = -1; break;
    }
    return y;
}
'''


def u32(raw, off):
    return struct.unpack_from("<I", raw, off)[0]


def pe_image(raw):
    assert raw[:2] == b"MZ", raw[:2]
    pe = u32(raw, 0x3c)
    assert raw[pe:pe + 4] == b"PE\0\0"
    coff = pe + 4
    machine, sections, _, symbols, symbol_count, optional_size, _ = struct.unpack_from(
        "<HHIIIHH", raw, coff
    )
    assert machine == 0x14c
    assert optional_size == 0xe0 and symbols == 0 and symbol_count == 0
    optional = coff + 20
    assert struct.unpack_from("<H", raw, optional)[0] == 0x10b
    image_base = u32(raw, optional + 28)
    headers_size = u32(raw, optional + 60)
    directories = optional + 96
    export_rva, export_size = struct.unpack_from("<II", raw, directories)
    table = optional + optional_size
    section_rows = []
    for index in range(sections):
        off = table + index * 40
        vsize, rva, raw_size, raw_off = struct.unpack_from("<IIII", raw, off + 8)
        section_rows.append((rva, max(vsize, raw_size), raw_off))

    def file_offset(rva):
        if rva < headers_size:
            return rva
        for start, size, raw_off in section_rows:
            if start <= rva < start + size:
                return raw_off + rva - start
        raise AssertionError(f"unmapped RVA {rva:#x}")

    assert export_size
    exp = file_offset(export_rva)
    # IMAGE_EXPORT_DIRECTORY: Base, count, name count, then the three RVAs.
    count, name_count = struct.unpack_from("<II", raw, exp + 20)
    functions_rva, names_rva, ordinals_rva = struct.unpack_from("<III", raw, exp + 28)
    names_off = file_offset(names_rva)
    exports = {}
    assert count >= name_count
    for i in range(name_count):
        ordinal = struct.unpack_from("<H", raw, file_offset(ordinals_rva) + i * 2)[0]
        name_off = file_offset(u32(raw, names_off + i * 4))
        end = raw.index(0, name_off)
        name = raw[name_off:end].decode("ascii")
        rva = u32(raw, file_offset(functions_rva) + ordinal * 4)
        exports[name] = (image_base + rva, rva)
    return image_base, exports


def objdump_rows(path):
    dump = run("llvm-objdump", "-d", "-z", "--x86-asm-syntax=intel", str(path))
    rows = []
    for line in dump.splitlines():
        match = re.match(r"^\s*([0-9a-f]+):\s+((?:[0-9a-f]{2} )+)\s+(.*)$", line)
        if match:
            rows.append({
                "va": int(match.group(1), 16),
                "bytes": bytes.fromhex(match.group(2)),
                "text": match.group(3).strip(),
            })
    assert rows, dump
    return rows


with tempfile.TemporaryDirectory(prefix="defogger-context-i386-") as directory:
    tmp = Path(directory)
    source = tmp / "context_i386.cpp"
    obj = tmp / "context_i386.obj"
    dll = tmp / "context_i386.dll"
    link_map = tmp / "context_i386.map"
    source.write_text(SOURCE)

    run("clang++", "-target", "i686-pc-windows-msvc", "-O2",
        "-fno-asynchronous-unwind-tables", "-fno-stack-protector",
        "-fno-optimize-sibling-calls", "-c", str(source), "-o", str(obj))
    run("lld-link", "/dll", "/noentry", "/nodefaultlib", "/machine:x86",
        "/base:0x400000", "/out:" + str(dll), str(obj), "/map:" + str(link_map))
    assert link_map.exists() and link_map.stat().st_size
    image_base, exports = pe_image(dll.read_bytes())
    assert image_base == 0x400000
    assert set(exports) == {"fp_getter", "indirect_call", "switch_jump"}, exports

    # lld produced a genuinely stripped image: no COFF symbol/string table and
    # exports (not debug symbols) are the only names used for discovery.
    headers = run("llvm-readobj", "--file-headers", str(dll))
    assert "Machine: IMAGE_FILE_MACHINE_I386" in headers
    assert "PointerToSymbolTable: 0x0" in headers
    assert "SymbolCount: 0" in headers

    rows = objdump_rows(dll)
    starts = {name: value[0] for name, value in exports.items()}
    ends = {}
    for name, start in starts.items():
        local = sorted(row["va"] for row in rows if row["va"] >= start)
        following = min((va for va in local if va >= start + 16 and va in starts.values()), default=None)
        end = following if following is not None else max(row["va"] + len(row["bytes"]) for row in rows)
        ends[name] = end

    getter = [row for row in rows if starts["fp_getter"] <= row["va"] < starts["indirect_call"]]
    assert any(row["bytes"][0] in (0xd8, 0xd9, 0xdb, 0xdd) for row in getter), getter
    assert any("fld" in row["text"] for row in getter), getter

    indirect_start = starts["indirect_call"]
    call_rows = [row for row in rows if indirect_start <= row["va"] < starts["switch_jump"]]
    indirect_call = next(row for row in call_rows if row["text"].startswith("call") and "[" in row["text"])
    assert indirect_call["bytes"][0:1] == b"\xff" and (indirect_call["bytes"][1] >> 3) & 7 == 2

    switch_start = starts["switch_jump"]
    switch_rows = [row for row in rows if row["va"] >= switch_start]
    switch_jump = next(row for row in switch_rows if row["text"].startswith("jmp") and "[" in row["text"])
    assert switch_jump["bytes"][0:1] == b"\xff" and (switch_jump["bytes"][1] >> 3) & 7 == 4
    table_match = re.search(r"0x([0-9a-f]+)", switch_jump["text"])
    assert table_match, switch_jump
    table_va = int(table_match.group(1), 16)

    info = query("info", str(dll), "summary")
    assert info["format"] == "PE32" and info["arch"] == "x86_32" and info["bits"] == 32, info

    # Current disas must identify every oracle-derived feature by exact VA and
    # byte length, including indirect operands (whose target is not constant).
    for export_name in sorted(starts):
        start = starts[export_name]
        decoded = query("disas", str(dll), hex(start), "100")["instructions"]
        decoded_map = {int(item["va"], 16): item for item in decoded}
        expected = [row for row in rows if start <= row["va"] < ends[export_name]]
        assert expected and start in decoded_map, (export_name, decoded)
        for oracle in expected:
            assert oracle["va"] in decoded_map, (export_name, oracle, decoded)
            item = decoded_map[oracle["va"]]
            assert item["len"] == len(oracle["bytes"]), (oracle, item)

    dis_call = query("disas", str(dll), hex(indirect_call["va"]), "1")["instructions"][0]
    assert dis_call["len"] == len(indirect_call["bytes"]) and dis_call["cf"] == 4, dis_call
    assert "target" not in dis_call or int(dis_call["target"], 16) == 0, dis_call
    dis_jump = query("disas", str(dll), hex(switch_jump["va"]), "1")["instructions"][0]
    assert dis_jump["len"] == len(switch_jump["bytes"]) and dis_jump["cf"] == 5, dis_jump
    # For i386 `jmp [index*4 + table]`, 0x... is the referenced table base,
    # never a proven dynamic destination.
    assert "target" not in dis_jump and hex(table_va) in dis_jump["text"], dis_jump

    # x87 data instructions are not opaque unknowns and retain their exact bytes.
    fld = next(row for row in getter if "fld" in row["text"])
    dis_fld = query("disas", str(dll), hex(fld["va"]), "1")["instructions"][0]
    assert dis_fld["len"] == len(fld["bytes"]), (fld, dis_fld)

    context = query("context", str(dll), hex(starts["switch_jump"]),
                    "--expand", "instructions", "--limit", "100")
    assert context["schema"] == "defogger.function-context" and context["version"] == 1
    assert context["abi"] == "win32_x86"
    assert context["id"] == context["image"]["digest"] + ":" + hex(exports["switch_jump"][1])
    assert int(context["image"]["rva"], 16) == exports["switch_jump"][1]
    evidence = {int(item["va"], 16): item for item in context["evidence"]}
    assert switch_jump["va"] in evidence, context
    indexed_jump = evidence[switch_jump["va"]]
    assert indexed_jump["kind"] == "instruction" and indexed_jump["source"] == "decoded"
    assert indexed_jump["len"] == len(switch_jump["bytes"])
    assert indexed_jump["bytes"] == list(switch_jump["bytes"])
    assert indexed_jump["cf"] == "jump_indirect"
    assert indexed_jump["target"] is None
    assert context["facts"]["indirect_control_flow"] is True
    assert indexed_jump["memory"]["scale"] == 4
    assert indexed_jump["memory"]["displacement"] == hex(table_va)
    switches = context["switches"]["items"]
    assert len(switches) == 1 and switches[0]["at"] == hex(switch_jump["va"]), switches
    assert switches[0]["entries"] == 8 and switches[0]["table"] == hex(table_va)
    assert switches[0]["source"] == "inferred"
    assert evidence[int(switches[0]["guard"], 16)]["condition"] == "ugt"
    assert evidence[int(switches[0]["compare"], 16)]["immediate"] == "0x7"

    call_context = query("context", str(dll), hex(indirect_call["va"]),
                        "--expand", "instructions", "--limit", "100")
    call_evidence = {int(item["va"], 16): item for item in call_context["evidence"]}
    call_item = call_evidence[indirect_call["va"]]
    assert call_item["cf"] == "call_indirect" and call_item["target"] is None, call_item
    assert any(item["kind"] == "indirect_call" and item["target"] is None
               for item in call_context["unknown_control_flow"]["items"])

    fp_context = query("context", str(dll), hex(fld["va"]),
                       "--expand", "instructions", "--limit", "100")
    fp_evidence = {int(item["va"], 16): item for item in fp_context["evidence"]}
    assert fp_evidence[fld["va"]]["bytes"] == list(fld["bytes"]), fp_context
    assert fp_evidence[fld["va"]]["memory"]["read"]
    assert fp_evidence[fld["va"]]["memory"]["width"] == (8 if "qword" in fld["text"] else 4)

    print("PASS: stripped clang/MSVC PE32 i386 oracle, exports, jump table, indirect call, x87, and context evidence")
