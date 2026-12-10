package main

import (
	"strings"
	"testing"
)

func TestVariantMatches(t *testing.T) {
	cases := []struct {
		variants string
		target   string
		want     bool
	}{
		{"", "A7XX", true},
		{"A7XX", "A7XX", true},
		{"A7XX-", "A7XX", true},
		{"A5XX-", "A7XX", true},
		{"A8XX-", "A7XX", false},
		{"A2XX-A6XX", "A7XX", false},
		{"A5XX-A7XX", "A7XX", true},
		{"A3XX,A7XX", "A7XX", true},
		{"A2XX,A4XX", "A7XX", false},
	}
	for _, tc := range cases {
		got := variantMatches(tc.variants, "chip", tc.target)
		if got != tc.want {
			t.Errorf("variantMatches(%q, %q) = %v, want %v", tc.variants, tc.target, got, tc.want)
		}
	}
}

func TestFreedrenoParseVariantFiltering(t *testing.T) {
	xmlData := `<?xml version="1.0"?>
<database>
  <enum name="adreno_pm4_type3_packets" varset="chip">
    <value name="CP_NOP" value="0x10"/>
    <value name="CP_MEM_WRITE" value="0x3d"/>
    <value name="CP_EVENT_WRITE" value="0x46" variants="A2XX-A6XX"/>
    <value name="CP_EVENT_WRITE7" value="0x46" variants="A7XX-"/>
    <value name="CP_BARRIER" value="0x59" variants="A8XX-"/>
  </enum>
  <domain name="CP_EVENT_WRITE7" width="32" varset="chip">
    <enum name="event_write_src">
      <value value="0" name="EV_WRITE_USER_32B"/>
      <value value="1" name="EV_WRITE_USER_64B"/>
    </enum>
    <reg32 offset="0" name="0">
      <bitfield name="EVENT" low="0" high="7"/>
      <bitfield name="WRITE_SRC" low="20" high="22"/>
      <bitfield name="WRITE_ENABLED" pos="27"/>
    </reg32>
  </domain>
</database>`

	spec, err := parseFreedreno(strings.NewReader(xmlData), "A7XX", "", nil, nil)
	if err != nil {
		t.Fatalf("parseFreedreno failed: %v", err)
	}
	asm := string(formatSapphireAsm(spec, "test"))
	wantPresent := []string{
		"CP_NOP = 0x10",
		"CP_MEM_WRITE = 0x3d",
		"CP_EVENT_WRITE7 = 0x46",
		"EV_WRITE_USER_32B = 0x0",
		"EV_WRITE_USER_64B = 0x1",
		"CP_EVENT_WRITE7_0_WRITE_SRC_SHIFT = 20",
		"CP_EVENT_WRITE7_0_WRITE_SRC_MASK = 0x700000",
		"CP_EVENT_WRITE7_0_WRITE_ENABLED_SHIFT = 27",
		"CP_EVENT_WRITE7_0_WRITE_ENABLED_MASK = 0x8000000",
	}
	for _, w := range wantPresent {
		if !strings.Contains(asm, w) {
			t.Errorf("missing expected line %q in:\n%s", w, asm)
		}
	}
	for _, banned := range []string{"CP_EVENT_WRITE =", "CP_BARRIER ="} {
		if strings.Contains(asm, banned) {
			t.Errorf("unexpected non-A7XX symbol %q in:\n%s", banned, asm)
		}
	}
}

func TestGenXMLParse(t *testing.T) {
	xmlData := `<genxml name="XE2" gen="20">
  <instruction name="MI_STORE_DATA_IMM" length="4">
    <field name="Command Type" start="29" end="31" default="0"/>
    <field name="MI Command Opcode" start="23" end="28" default="32"/>
    <field name="DWord Length" start="0" end="9" default="2"/>
  </instruction>
</genxml>`
	spec, err := parseGenXML(strings.NewReader(xmlData), "XE", nil)
	if err != nil {
		t.Fatalf("parseGenXML failed: %v", err)
	}
	asm := string(formatSapphireAsm(spec, "test-genxml"))
	for _, w := range []string{
		"XE_MI_STORE_DATA_IMM_LENGTH = 4",
		"XE_MI_STORE_DATA_IMM_MI_COMMAND_OPCODE_SHIFT = 23",
		"XE_MI_STORE_DATA_IMM_MI_COMMAND_OPCODE_MASK = 0x1f800000",
		"XE_MI_STORE_DATA_IMM_MI_COMMAND_OPCODE_DEFAULT = 0x20",
	} {
		if !strings.Contains(asm, w) {
			t.Errorf("missing expected line %q in:\n%s", w, asm)
		}
	}
}

func TestAMDJSONParse(t *testing.T) {
	jsonData := `{
  "enums": {
    "PM4_OP": { "entries": [ { "name": "PKT3_WRITE_DATA", "value": 55 } ] }
  },
  "register_types": {
    "R_COMPUTE_PGM": { "fields": [ { "name": "VGPRS", "bits": [0, 5] } ] }
  },
  "register_mappings": [
    { "name": "COMPUTE_PGM_RSRC1", "map": { "at": 47120 }, "type_ref": "R_COMPUTE_PGM" }
  ]
}`
	spec, err := parseAMDJSON(strings.NewReader(jsonData), "AMD", nil)
	if err != nil {
		t.Fatalf("parseAMDJSON failed: %v", err)
	}
	asm := string(formatSapphireAsm(spec, "test-amd"))
	for _, w := range []string{
		"AMD_PKT3_WRITE_DATA = 0x37",
		"AMD_COMPUTE_PGM_RSRC1 = 0xb810",
		"AMD_COMPUTE_PGM_RSRC1_VGPRS_SHIFT = 0",
		"AMD_COMPUTE_PGM_RSRC1_VGPRS_MASK = 0x3f",
	} {
		if !strings.Contains(asm, w) {
			t.Errorf("missing expected line %q in:\n%s", w, asm)
		}
	}
}

func TestFreedrenoConflictAndNonChipStripe(t *testing.T) {
	stripeXML := `<database>
  <domain name="CP_DRAW_TEST" width="32">
    <stripe varset="mode" variants="MODE_A">
      <reg32 offset="3" name="OFF"/>
    </stripe>
    <stripe varset="mode" variants="MODE_B">
      <reg32 offset="6" name="OFF"/>
    </stripe>
  </domain>
</database>`
	spec, err := parseFreedreno(strings.NewReader(stripeXML), "A7XX", "", nil, nil)
	if err != nil {
		t.Fatalf("non-chip stripe should qualify instead of colliding: %v", err)
	}
	asm := string(formatSapphireAsm(spec, "stripe"))
	for _, w := range []string{
		"CP_DRAW_TEST_MODE_A_OFF_OFFSET = 0x3",
		"CP_DRAW_TEST_MODE_B_OFF_OFFSET = 0x6",
	} {
		if !strings.Contains(asm, w) {
			t.Errorf("missing expected line %q in:\n%s", w, asm)
		}
	}

	conflictXML := `<database>
  <enum name="bad_enum">
    <value name="DUP_SYM" value="0x1"/>
    <value name="DUP_SYM" value="0x2"/>
  </enum>
</database>`
	if _, err := parseFreedreno(strings.NewReader(conflictXML), "A7XX", "", nil, nil); err == nil {
		t.Fatalf("expected conflict error on duplicate symbol with different values")
	}

	bitsetXML := `<database>
  <domain name="A6XX" width="32">
    <bitset name="sp_xs_cntl_0" inline="yes">
      <bitfield name="THREADMODE" pos="0"/>
      <bitfield name="FULLREGFOOTPRINT" low="7" high="12"/>
    </bitset>
    <reg32 offset="0xa9b0" name="SP_CS_CNTL_0" type="sp_xs_cntl_0">
      <bitfield name="MERGEDREGS" pos="31"/>
    </reg32>
    <reg32 offset="0xdead" name="UNRELATED_REG"/>
  </domain>
</database>`
	bsSpec, err := parseFreedreno(strings.NewReader(bitsetXML), "A7XX", "", nil, parseAllowList("SP_CS_CNTL_0"))
	if err != nil {
		t.Fatalf("bitset expansion failed: %v", err)
	}
	bsAsm := string(formatSapphireAsm(bsSpec, "bitset"))
	for _, w := range []string{
		"SP_CS_CNTL_0_OFFSET = 0xa9b0",
		"SP_CS_CNTL_0_THREADMODE_SHIFT = 0",
		"SP_CS_CNTL_0_FULLREGFOOTPRINT_SHIFT = 7",
		"SP_CS_CNTL_0_FULLREGFOOTPRINT_MASK = 0x1f80",
		"SP_CS_CNTL_0_MERGEDREGS_SHIFT = 31",
	} {
		if !strings.Contains(bsAsm, w) {
			t.Errorf("missing expected bitset line %q in:\n%s", w, bsAsm)
		}
	}
	if strings.Contains(bsAsm, "UNRELATED_REG") {
		t.Errorf("unexpected filtered reg UNRELATED_REG in:\n%s", bsAsm)
	}
}

func TestKhdFromAsm(t *testing.T) {
	amdSrc := `
BOTTOM_OF_PIPE_TS = 0x28
COMPUTE_PGM_RSRC1 = 0xb848
COMPUTE_PGM_RSRC1_VGPRS_SHIFT = 0
COMPUTE_PGM_RSRC1_VGPRS_MASK = 0x3f
COMPUTE_PGM_RSRC1_MEM_ORDERED_SHIFT = 30
COMPUTE_PGM_RSRC1_MEM_ORDERED_MASK = 0x40000000
CB_COLOR0_BASE = 0x28c60
CB_COLOR0_BASE_EXT = 0x28e40
CB_COLOR0_BASE_EXT_BASE_256B_SHIFT = 0
CB_COLOR0_BASE_EXT_BASE_256B_MASK = 0xff
`
	consts, err := parseAsmRegConstants(strings.NewReader(amdSrc))
	if err != nil {
		t.Fatalf("parseAsmRegConstants failed: %v", err)
	}
	regs := buildKhdRegsFromAsm(consts, "amd")
	if len(regs) != 3 {
		t.Fatalf("got %d regs, want 3: %+v", len(regs), regs)
	}
	if regs[0].Name != "COMPUTE_PGM_RSRC1" || regs[0].SpaceExpr != "khd.SPACE_AMD_SH" {
		t.Fatalf("unexpected regs[0]: %+v", regs[0])
	}
	if len(regs[0].Fields) != 2 || regs[0].Fields[0].Name != "VGPRS" || regs[0].Fields[0].Width != 6 {
		t.Fatalf("unexpected fields on regs[0]: %+v", regs[0].Fields)
	}
	if regs[1].Name != "CB_COLOR0_BASE" || len(regs[1].Fields) != 0 {
		t.Fatalf("CB_COLOR0_BASE should not absorb CB_COLOR0_BASE_EXT fields: %+v", regs[1])
	}
	if regs[2].Name != "CB_COLOR0_BASE_EXT" || len(regs[2].Fields) != 1 || regs[2].Fields[0].Name != "BASE_256B" {
		t.Fatalf("unexpected regs[2]: %+v", regs[2])
	}
	asm := string(formatKhdRegsAsm(regs, buildKhdEnumGroups(consts, regs), "amd", "test", "amd_"))
	for _, want := range []string{
		"amd_REG_COUNT   = 3",
		"amd_FIELD_COUNT = 3",
		"amd_ENUM_COUNT  = 0",
		"region regs(base)",
		"region fields(base)",
		"region enums(base)",
		"region strings",
		`"COMPUTE_PGM_RSRC1"`,
	} {
		if !strings.Contains(asm, want) {
			t.Errorf("missing %q in:\n%s", want, asm)
		}
	}

	adrenoSrc := `
FMT6_8_8_8_8_UNORM = 0x30
THREAD64 = 0x0
THREAD128 = 0x1
SP_CS_CNTL_0_OFFSET = 0xa9b0
SP_CS_CNTL_0_THREADMODE_SHIFT = 0
SP_CS_CNTL_0_THREADMODE_MASK = 0x1
SP_CS_CNTL_0_FULLREGFOOTPRINT_SHIFT = 7
SP_CS_CNTL_0_FULLREGFOOTPRINT_MASK = 0x1f80
SP_CS_CNTL_0_THREADSIZE_SHIFT = 20
SP_CS_CNTL_0_THREADSIZE_MASK = 0x100000
`
	aconsts, err := parseAsmRegConstants(strings.NewReader(adrenoSrc))
	if err != nil {
		t.Fatalf("parseAsmRegConstants adreno failed: %v", err)
	}
	aregs := buildKhdRegsFromAsm(aconsts, "adreno")
	if len(aregs) != 1 || aregs[0].Name != "SP_CS_CNTL_0" || aregs[0].Offset != 0xa9b0 {
		t.Fatalf("unexpected adreno regs: %+v", aregs)
	}
	if len(aregs[0].Fields) != 3 || aregs[0].Fields[1].Width != 6 || aregs[0].Fields[2].EnumGroup != "adr_threadsize" {
		t.Fatalf("unexpected adreno fields: %+v", aregs[0].Fields)
	}
	aasm := string(formatKhdRegsAsm(aregs, buildKhdEnumGroups(aconsts, aregs), "adreno", "test", "adr_"))
	for _, want := range []string{
		"adr_ENUM_COUNT  = 2",
		"adr_e_0 - base, 2, 0",
		`"THREAD64"`,
		`"THREAD128"`,
	} {
		if !strings.Contains(aasm, want) {
			t.Errorf("missing %q in adreno KHD asm:\n%s", want, aasm)
		}
	}
}
