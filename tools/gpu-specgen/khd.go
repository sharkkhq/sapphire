// tools/gpu-specgen/khd.go — Emits deterministic, pre-sorted KHD v1 Kyogre assembly
// register & bitfield tables directly from std/gpu/*/*_regs.asm Layer 0 definitions.
package main

import (
	"bufio"
	"bytes"
	"fmt"
	"io"
	"math/bits"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

type khdEnumVal struct {
	Value uint64
	Name  string
}

type khdFieldDef struct {
	Name      string
	LSB       uint8
	Width     uint8
	Flags     uint16
	EnumGroup string // empty if field has no explicit enum association
}

type khdRegDef struct {
	Name        string
	SpaceExpr   string
	SpaceOrder  uint32
	Offset      uint64
	WidthBits   uint16
	AccessFlags uint16
	GenMaskExpr string
	Fields      []khdFieldDef
}

type khdFieldEnumKey struct {
	Arch  string
	Reg   string
	Field string
}

// Explicit, verified register-field -> enum-group side table.
// Every enum value is resolved strictly from parsed std/gpu/*/*_regs.asm constants
// (never guessed or fabricated).
var khdFieldEnumBindings = map[khdFieldEnumKey]string{
	// AMD GFX10/10.3
	{"amd", "CB_COLOR_CONTROL", "MODE"}:                   "amd_cb_mode",
	{"amd", "CB_COLOR_CONTROL", "ROP3"}:                   "amd_rop3",
	{"amd", "CB_COLOR0_INFO", "FORMAT"}:                   "amd_color_fmt",
	{"amd", "DB_Z_INFO", "FORMAT"}:                        "amd_z_fmt",
	{"amd", "DB_DEPTH_CONTROL", "ZFUNC"}:                  "amd_frag_func",
	{"amd", "DB_DEPTH_CONTROL", "STENCILFUNC"}:            "amd_frag_func",
	{"amd", "DB_DEPTH_CONTROL", "STENCILFUNC_BF"}:         "amd_frag_func",
	{"amd", "DB_SHADER_CONTROL", "Z_ORDER"}:               "amd_z_order",
	{"amd", "SPI_SHADER_Z_FORMAT", "Z_EXPORT_FORMAT"}:     "amd_spi_z_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL0_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL1_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL2_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL3_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL4_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL5_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL6_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	{"amd", "SPI_SHADER_COL_FORMAT", "COL7_EXPORT_FORMAT"}: "amd_spi_col_fmt",
	// Adreno A7xx
	{"adreno", "SP_CS_CNTL_0", "THREADSIZE"}:      "adr_threadsize",
	{"adreno", "SP_CS_CNTL_1", "CONSTANTRAMMODE"}: "adr_constlen",
}

var khdEnumGroupConsts = map[string][]string{
	"amd_cb_mode": {
		"CB_DISABLE", "CB_NORMAL", "CB_ELIMINATE_FAST_CLEAR", "CB_RESOLVE",
		"CB_DECOMPRESS", "CB_FMASK_DECOMPRESS", "CB_DCC_DECOMPRESS", "CB_RESERVED",
	},
	"amd_rop3": {
		"ROP3_CLEAR", "ROP3_NOR", "ROP3_AND_INVERTED", "ROP3_COPY_INVERTED",
		"ROP3_AND_REVERSE", "ROP3_INVERT", "ROP3_XOR", "ROP3_NAND",
		"ROP3_AND", "ROP3_EQUIVALENT", "ROP3_NO_OP", "ROP3_OR_INVERTED",
		"ROP3_COPY", "ROP3_OR_REVERSE", "ROP3_OR", "ROP3_SET",
	},
	"amd_color_fmt": {
		"COLOR_INVALID", "COLOR_8", "COLOR_16", "COLOR_8_8", "COLOR_32",
		"COLOR_16_16", "COLOR_10_11_11", "COLOR_11_11_10", "COLOR_10_10_10_2",
		"COLOR_2_10_10_10", "COLOR_8_8_8_8", "COLOR_32_32", "COLOR_16_16_16_16",
		"COLOR_32_32_32_32", "COLOR_5_6_5", "COLOR_1_5_5_5", "COLOR_5_5_5_1",
		"COLOR_4_4_4_4", "COLOR_8_24", "COLOR_24_8", "COLOR_X24_8_32_FLOAT",
		"COLOR_5_9_9_9",
	},
	"amd_z_fmt": {
		"Z_INVALID", "Z_16", "Z_24", "Z_32_FLOAT",
	},
	"amd_frag_func": {
		"FRAG_NEVER", "FRAG_LESS", "FRAG_EQUAL", "FRAG_LEQUAL",
		"FRAG_GREATER", "FRAG_NOTEQUAL", "FRAG_GEQUAL", "FRAG_ALWAYS",
	},
	"amd_z_order": {
		"LATE_Z", "EARLY_Z_THEN_LATE_Z", "RE_Z", "EARLY_Z_THEN_RE_Z",
	},
	"amd_spi_z_fmt": {
		"SPI_SHADER_NONE", "SPI_SHADER_1COMP", "SPI_SHADER_2COMP",
		"SPI_SHADER_4COMPRESS", "SPI_SHADER_4COMP",
	},
	"amd_spi_col_fmt": {
		"SPI_SHADER_ZERO", "SPI_SHADER_32_R", "SPI_SHADER_32_GR", "SPI_SHADER_32_AR",
		"SPI_SHADER_FP16_ABGR", "SPI_SHADER_UNORM16_ABGR", "SPI_SHADER_SNORM16_ABGR",
		"SPI_SHADER_UINT16_ABGR", "SPI_SHADER_SINT16_ABGR", "SPI_SHADER_32_ABGR",
	},
	"adr_threadsize": {
		"THREAD64", "THREAD128",
	},
	"adr_constlen": {
		"CONSTLEN_128", "CONSTLEN_192", "CONSTLEN_256", "CONSTLEN_512",
	},
}

func buildKhdEnumGroups(consts map[string]uint64, regs []khdRegDef) map[string][]khdEnumVal {
	used := make(map[string]bool)
	for _, r := range regs {
		for _, f := range r.Fields {
			if f.EnumGroup != "" {
				used[f.EnumGroup] = true
			}
		}
	}
	groups := make(map[string][]khdEnumVal)
	for gname := range used {
		names := khdEnumGroupConsts[gname]
		var vals []khdEnumVal
		for _, cn := range names {
			if v, ok := consts[cn]; ok {
				vals = append(vals, khdEnumVal{Value: v, Name: cn})
			}
		}
		if len(vals) == 0 {
			continue
		}
		sort.Slice(vals, func(i, j int) bool {
			if vals[i].Value != vals[j].Value {
				return vals[i].Value < vals[j].Value
			}
			return vals[i].Name < vals[j].Name
		})
		groups[gname] = vals
	}
	return groups
}

// parseAsmRegConstants parses `NAME = VALUE` lines from a Layer 0 Kyogre .asm file.
func parseAsmRegConstants(r io.Reader) (map[string]uint64, error) {
	consts := make(map[string]uint64)
	sc := bufio.NewScanner(r)
	for sc.Scan() {
		line := sc.Text()
		if idx := strings.Index(line, "//"); idx >= 0 {
			line = line[:idx]
		}
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		eq := strings.IndexByte(line, '=')
		if eq < 0 {
			continue
		}
		name := strings.TrimSpace(line[:eq])
		valStr := strings.TrimSpace(line[eq+1:])
		if name == "" || valStr == "" {
			continue
		}
		// Skip complex expressions (e.g. shifts or bitwise ops); registers/shifts/masks are literals.
		v, err := parseUint(valStr)
		if err != nil {
			continue
		}
		consts[name] = v
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	return consts, nil
}

func maskWidth(mask uint64, shift uint64) uint8 {
	shifted := mask >> shift
	if shifted == 0 {
		return 1
	}
	w := bits.Len64(shifted)
	if w > 64 {
		w = 64
	}
	return uint8(w)
}

func amdSpaceForOffset(off uint64) (string, uint32) {
	switch {
	case off >= 0x0000b000 && off < 0x0000c000:
		return "khd.KHD_SPACE_AMD_SH", 2
	case off >= 0x00028000 && off < 0x00030000:
		return "khd.KHD_SPACE_AMD_CONTEXT", 3
	case off >= 0x00030000 && off < 0x00040000:
		return "khd.KHD_SPACE_AMD_UCONFIG", 4
	default:
		return "khd.KHD_SPACE_AMD_MMIO", 1
	}
}

// buildKhdRegsFromAsm reconstructs sorted KHD registers and bitfields from parsed Layer 0 constants.
func buildKhdRegsFromAsm(consts map[string]uint64, arch string) []khdRegDef {
	// Step 1: Identify registers (value >= 0x100, not ending in _SHIFT/_MASK/_DEFAULT/_LENGTH).
	type regEntry struct {
		rawPrefix string // prefix used for <rawPrefix>_<FIELD>_SHIFT/_MASK
		dispName  string
		offset    uint64
		spaceExpr string
		spaceOrd  uint32
	}
	var regCandidates []regEntry
	for name, val := range consts {
		if strings.HasSuffix(name, "_SHIFT") ||
			strings.HasSuffix(name, "_DEFAULT") || strings.HasSuffix(name, "_LENGTH") {
			continue
		}
		if strings.HasSuffix(name, "_MASK") {
			// Only skip bitfield masks (which have a companion _SHIFT constant);
			// actual registers like CB_TARGET_MASK / CB_SHADER_MASK have no _SHIFT.
			if _, hasShift := consts[strings.TrimSuffix(name, "_MASK")+"_SHIFT"]; hasShift {
				continue
			}
		}
		if val < 0x100 {
			continue
		}
		disp := name
		rawPrefix := name
		if arch == "adreno" && strings.HasSuffix(name, "_OFFSET") {
			disp = strings.TrimSuffix(name, "_OFFSET")
			rawPrefix = disp
		}
		var spaceExpr string
		var spaceOrd uint32
		if arch == "amd" {
			spaceExpr, spaceOrd = amdSpaceForOffset(val)
		} else {
			spaceExpr, spaceOrd = "khd.KHD_SPACE_ADRENO_REG", 10
		}
		regCandidates = append(regCandidates, regEntry{
			rawPrefix: rawPrefix,
			dispName:  disp,
			offset:    val,
			spaceExpr: spaceExpr,
			spaceOrd:  spaceOrd,
		})
	}

	// Deterministic sort before deduplicating aliases at the same (space, offset).
	sort.Slice(regCandidates, func(i, j int) bool {
		if regCandidates[i].spaceOrd != regCandidates[j].spaceOrd {
			return regCandidates[i].spaceOrd < regCandidates[j].spaceOrd
		}
		if regCandidates[i].offset != regCandidates[j].offset {
			return regCandidates[i].offset < regCandidates[j].offset
		}
		return regCandidates[i].dispName < regCandidates[j].dispName
	})

	type spaceOffKey struct {
		space uint32
		off   uint64
	}
	seenKey := make(map[spaceOffKey]bool)
	var regs []khdRegDef
	genExpr := "khd.KHD_GEN_ALL"
	if arch == "adreno" {
		genExpr = "khd.KHD_GEN_ADRENO_A7XX"
	}

	// Map each <REG>_<FIELD>_SHIFT to its longest matching register rawPrefix so
	// fields of e.g. CB_COLOR0_BASE_EXT never attach to CB_COLOR0_BASE.
	regByPrefix := make(map[string]int, len(regs))
	var prefixes []string
	for _, rc := range regCandidates {
		k := spaceOffKey{rc.spaceOrd, rc.offset}
		if seenKey[k] {
			continue
		}
		seenKey[k] = true
		idx := len(regs)
		regs = append(regs, khdRegDef{
			Name:        rc.dispName,
			SpaceExpr:   rc.spaceExpr,
			SpaceOrder:  rc.spaceOrd,
			Offset:      rc.offset,
			WidthBits:   32,
			AccessFlags: 3, // KHD_REG_R | KHD_REG_W
			GenMaskExpr: genExpr,
		})
		regByPrefix[rc.rawPrefix] = idx
		prefixes = append(prefixes, rc.rawPrefix)
	}
	// Sort prefixes longest-first for unambiguous field ownership.
	sort.Slice(prefixes, func(i, j int) bool {
		if len(prefixes[i]) != len(prefixes[j]) {
			return len(prefixes[i]) > len(prefixes[j])
		}
		return prefixes[i] < prefixes[j]
	})

	for cname, shiftVal := range consts {
		if !strings.HasSuffix(cname, "_SHIFT") || shiftVal > 63 {
			continue
		}
		stem := strings.TrimSuffix(cname, "_SHIFT")
		maskVal, ok := consts[stem+"_MASK"]
		if !ok {
			continue
		}
		for _, pfx := range prefixes {
			if strings.HasPrefix(stem, pfx+"_") {
				fldName := strings.TrimPrefix(stem, pfx+"_")
				if fldName == "" {
					break
				}
				w := maskWidth(maskVal, shiftVal)
				var flags uint16
				if strings.Contains(fldName, "RESERVED") || strings.HasPrefix(fldName, "UNK") {
					flags |= 4 // KHD_FLD_RESERVED
				}
				idx := regByPrefix[pfx]
				enumGrp := khdFieldEnumBindings[khdFieldEnumKey{arch, regs[idx].Name, fldName}]
				regs[idx].Fields = append(regs[idx].Fields, khdFieldDef{
					Name:      fldName,
					LSB:       uint8(shiftVal),
					Width:     w,
					Flags:     flags,
					EnumGroup: enumGrp,
				})
				break
			}
		}
	}
	for i := range regs {
		sort.Slice(regs[i].Fields, func(a, b int) bool {
			if regs[i].Fields[a].LSB != regs[i].Fields[b].LSB {
				return regs[i].Fields[a].LSB < regs[i].Fields[b].LSB
			}
			return regs[i].Fields[a].Name < regs[i].Fields[b].Name
		})
	}
	return regs
}

// formatKhdRegsAsm emits a Kyogre .asm module with parameterized regions:
//   - regs(base)
//   - fields(base)
//   - enums(base)
//   - strings
// plus REG_COUNT, FIELD_COUNT, and ENUM_COUNT constants. Zero bytes emitted on import.
func formatKhdRegsAsm(regs []khdRegDef, enumGroups map[string][]khdEnumVal, arch string, sourceDesc string, symPrefix string) []byte {
	var buf bytes.Buffer
	totalFields := 0
	for _, r := range regs {
		totalFields += len(r.Fields)
	}

	// Deterministic ordered list of emitted enum groups
	var groupNames []string
	for g := range enumGroups {
		groupNames = append(groupNames, g)
	}
	sort.Strings(groupNames)
	groupIdx := make(map[string]int, len(groupNames))
	totalEnums := 0
	for i, g := range groupNames {
		groupIdx[g] = i
		totalEnums += len(enumGroups[g])
	}

	// Deduplicate strings deterministically
	strIndex := make(map[string]int)
	var strList []string
	intern := func(s string) int {
		if idx, ok := strIndex[s]; ok {
			return idx
		}
		idx := len(strList)
		strIndex[s] = idx
		strList = append(strList, s)
		return idx
	}
	for _, r := range regs {
		intern(r.Name)
		for _, f := range r.Fields {
			intern(f.Name)
		}
	}
	for _, g := range groupNames {
		for _, ev := range enumGroups[g] {
			intern(ev.Name)
		}
	}

	genExpr := "khd.KHD_GEN_ALL"
	if arch == "adreno" {
		genExpr = "khd.KHD_GEN_ADRENO_A7XX"
	}

	fmt.Fprintf(&buf, "// Generated by tools/gpu-specgen from %s\n", sourceDesc)
	fmt.Fprintf(&buf, "// KHD v1 pre-sorted register, bitfield & enum table (0 bytes emitted on import).\n\n")
	fmt.Fprintf(&buf, "import \"defogger/desc/schema.asm\" as khd\n\n")
	fmt.Fprintf(&buf, "%sREG_COUNT   = %d\n", symPrefix, len(regs))
	fmt.Fprintf(&buf, "%sFIELD_COUNT = %d\n", symPrefix, totalFields)
	fmt.Fprintf(&buf, "%sENUM_COUNT  = %d\n\n", symPrefix, totalEnums)

	// Emit KhdReg[] region
	fmt.Fprintf(&buf, "region regs(base)\n")
	for i, r := range regs {
		sIdx := strIndex[r.Name]
		fmt.Fprintf(&buf, "    // [%d] %s @ 0x%x (%d fields)\n", i, r.Name, r.Offset, len(r.Fields))
		fmt.Fprintf(&buf, "    dword %s\n", r.SpaceExpr)
		fmt.Fprintf(&buf, "    word %d, %d\n", r.WidthBits, r.AccessFlags)
		fmt.Fprintf(&buf, "    qword 0x%x\n", r.Offset)
		fmt.Fprintf(&buf, "    dword %ss_%d - base\n", symPrefix, sIdx)
		fmt.Fprintf(&buf, "    dword %s\n", r.GenMaskExpr)
		if len(r.Fields) > 0 {
			fmt.Fprintf(&buf, "    dword %sf_%d - base\n", symPrefix, i)
		} else {
			fmt.Fprintf(&buf, "    dword 0\n")
		}
		fmt.Fprintf(&buf, "    dword %d\n", len(r.Fields))
		fmt.Fprintf(&buf, "    qword 0\n")
	}
	fmt.Fprintf(&buf, "end\n\n")

	// Emit KhdField[] region
	fmt.Fprintf(&buf, "region fields(base)\n")
	for i, r := range regs {
		if len(r.Fields) == 0 {
			continue
		}
		fmt.Fprintf(&buf, "%sf_%d:\n", symPrefix, i)
		for _, f := range r.Fields {
			sIdx := strIndex[f.Name]
			fmt.Fprintf(&buf, "    dword %ss_%d - base\n", symPrefix, sIdx)
			fmt.Fprintf(&buf, "    byte %d, %d\n", f.LSB, f.Width)
			fmt.Fprintf(&buf, "    word %d\n", f.Flags)
			fmt.Fprintf(&buf, "    dword %s\n", r.GenMaskExpr)
			if vals, ok := enumGroups[f.EnumGroup]; ok && len(vals) > 0 {
				fmt.Fprintf(&buf, "    dword %se_%d - base, %d, 0\n", symPrefix, groupIdx[f.EnumGroup], len(vals))
			} else {
				fmt.Fprintf(&buf, "    dword 0, 0, 0\n")
			}
		}
	}
	fmt.Fprintf(&buf, "end\n\n")

	// Emit KhdEnum[] region (sorted ascending by value within each slice)
	fmt.Fprintf(&buf, "region enums(base)\n")
	for i, g := range groupNames {
		fmt.Fprintf(&buf, "%se_%d: // %s\n", symPrefix, i, g)
		for _, ev := range enumGroups[g] {
			sIdx := strIndex[ev.Name]
			fmt.Fprintf(&buf, "    qword 0x%x\n", ev.Value)
			fmt.Fprintf(&buf, "    dword %ss_%d - base, %s\n", symPrefix, sIdx, genExpr)
		}
	}
	fmt.Fprintf(&buf, "end\n\n")

	// Emit NUL-terminated string pool region
	fmt.Fprintf(&buf, "region strings\n")
	for idx, s := range strList {
		fmt.Fprintf(&buf, "%ss_%d: byte %q, 0\n", symPrefix, idx, s)
	}
	fmt.Fprintf(&buf, "end\n")

	return buf.Bytes()
}

func generateKhdFromAsmFiles(inCSV, arch, symPrefix string) ([]byte, error) {
	merged := make(map[string]uint64)
	var basenames []string
	for _, p := range strings.Split(inCSV, ",") {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		f, err := os.Open(p)
		if err != nil {
			return nil, fmt.Errorf("opening %s: %w", p, err)
		}
		consts, err := parseAsmRegConstants(f)
		f.Close()
		if err != nil {
			return nil, fmt.Errorf("parsing %s: %w", p, err)
		}
		for k, v := range consts {
			if prev, ok := merged[k]; ok && prev != v {
				return nil, fmt.Errorf("conflicting constant %s: 0x%x vs 0x%x", k, prev, v)
			}
			merged[k] = v
		}
		basenames = append(basenames, filepath.Base(p))
	}
	regs := buildKhdRegsFromAsm(merged, arch)
	enumGroups := buildKhdEnumGroups(merged, regs)
	desc := fmt.Sprintf("khd-%s-asm (%s)", arch, strings.Join(basenames, ", "))
	return formatKhdRegsAsm(regs, enumGroups, arch, desc, symPrefix), nil
}
