// tools/gpu-specgen — Ingests Mesa/vendor machine-readable GPU hardware specs
// (Freedreno Envytools XML, Intel genxml, AMD Mesa register JSON) and emits
// deterministic Layer 0 Sapphire assembly definitions (0 bytes emitted on import).
package main

import (
	"bytes"
	"encoding/json"
	"encoding/xml"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

type ConstDef struct {
	Name  string
	Value uint64
	Hex   bool
}

type SpecOutput struct {
	Header    string
	Defs      []ConstDef
	Conflicts []string
}

func (s *SpecOutput) add(name string, val uint64, hex bool, seen map[string]uint64) {
	id := sanitizeIdent(name)
	if id == "" {
		return
	}
	if prev, ok := seen[id]; ok {
		if prev == val {
			return
		}
		s.Conflicts = append(s.Conflicts, fmt.Sprintf("%s: 0x%x vs 0x%x", id, prev, val))
		return
	}
	seen[id] = val
	s.Defs = append(s.Defs, ConstDef{Name: id, Value: val, Hex: hex})
}

func sanitizeIdent(raw string) string {
	var b strings.Builder
	for i := 0; i < len(raw); i++ {
		c := raw[i]
		if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' {
			if c >= 'a' && c <= 'z' {
				c -= 'a' - 'A'
			}
			b.WriteByte(c)
		} else if c == ' ' || c == '-' || c == '.' || c == '/' {
			b.WriteByte('_')
		}
	}
	out := strings.Trim(b.String(), "_")
	for strings.Contains(out, "__") {
		out = strings.ReplaceAll(out, "__", "_")
	}
	if out == "" {
		return ""
	}
	if out[0] >= '0' && out[0] <= '9' {
		out = "R_" + out
	}
	return out
}

func parseUint(s string) (uint64, error) {
	s = strings.TrimSpace(s)
	if s == "" {
		return 0, fmt.Errorf("empty integer")
	}
	return strconv.ParseUint(s, 0, 64)
}

func bitMask(low, high uint64) uint64 {
	if high < low || high >= 64 {
		return 0
	}
	width := high - low + 1
	if width == 64 {
		return ^uint64(0)
	}
	return ((uint64(1) << width) - 1) << low
}

// ============================================================================
// Variant matching for Mesa Freedreno/Envytools XML (e.g. A7XX, A5XX-, A2XX-A6XX)
// ============================================================================

var chipOrder = map[string]int{
	"A2XX": 2,
	"A3XX": 3,
	"A4XX": 4,
	"A5XX": 5,
	"A6XX": 6,
	"A7XX": 7,
	"A8XX": 8,
}

func variantMatches(variantsAttr, varsetAttr, target string) bool {
	if variantsAttr == "" || target == "" {
		return true
	}
	if varsetAttr != "" && varsetAttr != "chip" {
		return true
	}
	target = strings.ToUpper(strings.TrimSpace(target))
	tRank, tKnown := chipOrder[target]

	for _, part := range strings.Split(variantsAttr, ",") {
		p := strings.ToUpper(strings.TrimSpace(part))
		if p == "" {
			continue
		}
		if p == target {
			return true
		}
		if !tKnown {
			continue
		}
		if strings.HasSuffix(p, "-") {
			loName := strings.TrimSuffix(p, "-")
			if loRank, ok := chipOrder[loName]; ok && tRank >= loRank {
				return true
			}
			continue
		}
		if idx := strings.IndexByte(p, '-'); idx > 0 {
			loName := p[:idx]
			hiName := p[idx+1:]
			loRank, okLo := chipOrder[loName]
			hiRank, okHi := chipOrder[hiName]
			if okLo && okHi && tRank >= loRank && tRank <= hiRank {
				return true
			}
		}
	}
	return false
}

// ============================================================================
// Format 1: Mesa Freedreno / Envytools XML
// ============================================================================

type fdNode struct {
	XMLName xml.Name
	Attrs   []xml.Attr `xml:",any,attr"`
	Nodes   []fdNode   `xml:",any"`
}

func (n *fdNode) attr(k string) string {
	for _, a := range n.Attrs {
		if a.Name.Local == k {
			return a.Value
		}
	}
	return ""
}

func parseFreedreno(r io.Reader, variant, prefix string, allow, allowRegs map[string]bool) (*SpecOutput, error) {
	dec := xml.NewDecoder(r)
	var root fdNode
	if err := dec.Decode(&root); err != nil {
		return nil, fmt.Errorf("freedreno xml: %w", err)
	}
	out := &SpecOutput{}
	seen := make(map[string]uint64)

	// Pass 1: index <bitset name="..."> definitions (filtered by chip variant)
	bitsets := make(map[string][]*fdNode)
	var collectBitsets func(n *fdNode)
	collectBitsets = func(n *fdNode) {
		if !variantMatches(n.attr("variants"), n.attr("varset"), variant) {
			return
		}
		if n.XMLName.Local == "bitset" {
			if name := n.attr("name"); name != "" {
				bitsets[name] = append(bitsets[name], n)
			}
		}
		for i := range n.Nodes {
			collectBitsets(&n.Nodes[i])
		}
	}
	collectBitsets(&root)

	emitBitfields := func(regPrefix string, nodes []fdNode) {
		for i := range nodes {
			bf := &nodes[i]
			if bf.XMLName.Local != "bitfield" {
				continue
			}
			if !variantMatches(bf.attr("variants"), bf.attr("varset"), variant) {
				continue
			}
			bfName := bf.attr("name")
			if bfName == "" {
				continue
			}
			var lo, hi uint64
			if posStr := bf.attr("pos"); posStr != "" {
				p, err := parseUint(posStr)
				if err != nil {
					continue
				}
				lo, hi = p, p
			} else {
				var err1, err2 error
				lo, err1 = parseUint(bf.attr("low"))
				hi, err2 = parseUint(bf.attr("high"))
				if err1 != nil || err2 != nil {
					continue
				}
			}
			full := regPrefix + "_" + bfName
			out.add(full+"_SHIFT", lo, false, seen)
			out.add(full+"_MASK", bitMask(lo, hi), true, seen)
		}
	}

	var walk func(n *fdNode, domainPrefix string, inAllowed bool)
	walk = func(n *fdNode, domainPrefix string, inAllowed bool) {
		tag := n.XMLName.Local
		variants := n.attr("variants")
		varset := n.attr("varset")
		if !variantMatches(variants, varset, variant) {
			return
		}
		switch tag {
		case "bitset":
			return
		case "enum":
			ename := n.attr("name")
			allowed := (inAllowed && len(allowRegs) == 0) ||
				(len(allow) == 0 && len(allowRegs) == 0) ||
				allow[ename] || allowRegs[ename]
			if !allowed {
				return
			}
			for i := range n.Nodes {
				child := &n.Nodes[i]
				if child.XMLName.Local != "value" {
					continue
				}
				if !variantMatches(child.attr("variants"), child.attr("varset"), variant) {
					continue
				}
				vstr := child.attr("value")
				if vstr == "" {
					continue
				}
				v, err := parseUint(vstr)
				if err != nil {
					continue
				}
				name := child.attr("name")
				if prefix != "" {
					name = prefix + "_" + name
				}
				out.add(name, v, true, seen)
			}
			return
		case "domain":
			dname := n.attr("name")
			domAllowed := len(allow) == 0 || allow[dname]
			if !domAllowed && len(allowRegs) == 0 {
				return
			}
			dp := dname
			if len(allowRegs) > 0 && !allow[dname] {
				dp = ""
			}
			if prefix != "" {
				if dp != "" {
					dp = prefix + "_" + dp
				} else {
					dp = prefix
				}
			}
			for i := range n.Nodes {
				walk(&n.Nodes[i], dp, domAllowed)
			}
			return
		case "stripe":
			sp := domainPrefix
			if varset != "" && varset != "chip" {
				qual := n.attr("prefix")
				if qual == "" {
					qual = variants
				}
				if qual != "" {
					if sp != "" {
						sp = sp + "_" + qual
					} else {
						sp = qual
					}
				}
			}
			for i := range n.Nodes {
				walk(&n.Nodes[i], sp, inAllowed)
			}
			return
		case "reg32", "reg64":
			rname := n.attr("name")
			if len(allowRegs) > 0 {
				if !allowRegs[rname] {
					return
				}
			} else if !inAllowed {
				return
			}
			offStr := n.attr("offset")
			regPrefix := domainPrefix
			if rname != "" {
				if regPrefix != "" {
					regPrefix = regPrefix + "_" + rname
				} else {
					regPrefix = rname
				}
			}
			if offStr != "" {
				if off, err := parseUint(offStr); err == nil {
					out.add(regPrefix+"_OFFSET", off, true, seen)
				}
			}
			if typeRef := n.attr("type"); typeRef != "" {
				for _, bs := range bitsets[typeRef] {
					emitBitfields(regPrefix, bs.Nodes)
				}
			}
			emitBitfields(regPrefix, n.Nodes)
			return
		default:
			for i := range n.Nodes {
				walk(&n.Nodes[i], domainPrefix, inAllowed)
			}
		}
	}

	walk(&root, "", false)
	if len(out.Conflicts) > 0 {
		return nil, fmt.Errorf("freedreno xml: conflicting symbol values: %s", strings.Join(out.Conflicts, "; "))
	}
	return out, nil
}

// ============================================================================
// Format 2: Mesa Intel genxml
// ============================================================================

type gxRoot struct {
	Name         string     `xml:"name,attr"`
	Gen          string     `xml:"gen,attr"`
	Enums        []gxEnum   `xml:"enum"`
	Structs      []gxBlock  `xml:"struct"`
	Instructions []gxBlock  `xml:"instruction"`
}

type gxEnum struct {
	Name   string    `xml:"name,attr"`
	Prefix string    `xml:"prefix,attr"`
	Values []gxValue `xml:"value"`
}

type gxValue struct {
	Name  string `xml:"name,attr"`
	Value string `xml:"value,attr"`
}

type gxBlock struct {
	Name   string    `xml:"name,attr"`
	Length string    `xml:"length,attr"`
	Fields []gxField `xml:"field"`
}

type gxField struct {
	Name    string `xml:"name,attr"`
	Start   string `xml:"start,attr"`
	End     string `xml:"end,attr"`
	Default string `xml:"default,attr"`
}

func parseGenXML(r io.Reader, prefix string, allow map[string]bool) (*SpecOutput, error) {
	var root gxRoot
	if err := xml.NewDecoder(r).Decode(&root); err != nil {
		return nil, fmt.Errorf("genxml: %w", err)
	}
	out := &SpecOutput{}
	seen := make(map[string]uint64)

	pfx := func(name string) string {
		if prefix != "" {
			return prefix + "_" + name
		}
		return name
	}

	for _, e := range root.Enums {
		if len(allow) > 0 && !allow[e.Name] {
			continue
		}
		for _, v := range e.Values {
			val, err := parseUint(v.Value)
			if err != nil {
				continue
			}
			nm := v.Name
			if e.Prefix != "" {
				nm = e.Prefix + "_" + nm
			}
			out.add(pfx(nm), val, true, seen)
		}
	}

	emitBlock := func(b gxBlock) {
		if len(allow) > 0 && !allow[b.Name] {
			return
		}
		if b.Length != "" {
			if ln, err := parseUint(b.Length); err == nil {
				out.add(pfx(b.Name+"_LENGTH"), ln, false, seen)
			}
		}
		for _, f := range b.Fields {
			if f.Name == "" {
				continue
			}
			st, err1 := parseUint(f.Start)
			en, err2 := parseUint(f.End)
			if err1 != nil || err2 != nil {
				continue
			}
			dword := st / 32
			lo := st % 32
			hi := en - dword*32
			base := pfx(b.Name + "_" + f.Name)
			out.add(base+"_DW", dword, false, seen)
			out.add(base+"_SHIFT", lo, false, seen)
			if hi < 64 {
				out.add(base+"_MASK", bitMask(lo, hi), true, seen)
			}
			if f.Default != "" {
				if dv, err := parseUint(f.Default); err == nil {
					out.add(base+"_DEFAULT", dv, true, seen)
				}
			}
		}
	}

	for _, s := range root.Structs {
		emitBlock(s)
	}
	for _, ins := range root.Instructions {
		emitBlock(ins)
	}
	if len(out.Conflicts) > 0 {
		return nil, fmt.Errorf("genxml: conflicting symbol values: %s", strings.Join(out.Conflicts, "; "))
	}
	return out, nil
}

// ============================================================================
// Format 3: Mesa AMD Register JSON (src/amd/registers/*.json)
// ============================================================================

type amdJSON struct {
	Enums    map[string]amdEnum     `json:"enums"`
	RegTypes map[string]amdRegType  `json:"register_types"`
	Mappings []amdRegMapping        `json:"register_mappings"`
}

type amdEnum struct {
	Entries []struct {
		Name  string `json:"name"`
		Value uint64 `json:"value"`
	} `json:"entries"`
}

type amdRegType struct {
	Fields []struct {
		Name string    `json:"name"`
		Bits [2]uint64 `json:"bits"`
	} `json:"fields"`
}

type amdRegMapping struct {
	Name    string `json:"name"`
	Map     struct {
		At uint64 `json:"at"`
	} `json:"map"`
	TypeRef string `json:"type_ref"`
}

func parseAMDJSON(r io.Reader, prefix string, allow map[string]bool) (*SpecOutput, error) {
	var doc amdJSON
	if err := json.NewDecoder(r).Decode(&doc); err != nil {
		return nil, fmt.Errorf("amd-json: %w", err)
	}
	out := &SpecOutput{}
	seen := make(map[string]uint64)

	pfx := func(name string) string {
		if prefix != "" {
			return prefix + "_" + name
		}
		return name
	}

	var enumKeys []string
	for k := range doc.Enums {
		enumKeys = append(enumKeys, k)
	}
	sort.Strings(enumKeys)
	for _, k := range enumKeys {
		if len(allow) > 0 && !allow[k] {
			continue
		}
		for _, e := range doc.Enums[k].Entries {
			out.add(pfx(e.Name), e.Value, true, seen)
		}
	}

	for _, m := range doc.Mappings {
		if len(allow) > 0 && !allow[m.Name] {
			continue
		}
		out.add(pfx(m.Name), m.Map.At, true, seen)
		if rt, ok := doc.RegTypes[m.TypeRef]; ok {
			for _, f := range rt.Fields {
				base := pfx(m.Name + "_" + f.Name)
				out.add(base+"_SHIFT", f.Bits[0], false, seen)
				out.add(base+"_MASK", bitMask(f.Bits[0], f.Bits[1]), true, seen)
			}
		}
	}
	if len(out.Conflicts) > 0 {
		return nil, fmt.Errorf("amd-json: conflicting symbol values: %s", strings.Join(out.Conflicts, "; "))
	}
	return out, nil
}

// ============================================================================
// Sapphire Layer 0 .asm Emitter
// ============================================================================

func formatSapphireAsm(out *SpecOutput, sourceDesc string) []byte {
	sort.Slice(out.Defs, func(i, j int) bool {
		return out.Defs[i].Name < out.Defs[j].Name
	})
	var buf bytes.Buffer
	fmt.Fprintf(&buf, "// Generated by tools/gpu-specgen from %s\n", sourceDesc)
	fmt.Fprintf(&buf, "// Layer 0 hardware constants (0 bytes emitted on import; zero dependencies)\n\n")
	for _, d := range out.Defs {
		if d.Hex {
			fmt.Fprintf(&buf, "%s = 0x%x\n", d.Name, d.Value)
		} else {
			fmt.Fprintf(&buf, "%s = %d\n", d.Name, d.Value)
		}
	}
	return buf.Bytes()
}

func parseAllowList(csv string) map[string]bool {
	m := make(map[string]bool)
	for _, part := range strings.Split(csv, ",") {
		p := strings.TrimSpace(part)
		if p != "" {
			m[p] = true
		}
	}
	return m
}

func main() {
	format := flag.String("format", "freedreno", "input spec format: freedreno | genxml | amd-json | khd-amd-asm | khd-adreno-asm")
	inPath := flag.String("in", "", "input XML/JSON spec file path (or comma-separated *_regs.asm paths for khd-*-asm)")
	outPath := flag.String("out", "-", "output Sapphire .asm file path ('-' for stdout)")
	variant := flag.String("variant", "", "target chip variant for freedreno XML (e.g. A7XX)")
	prefix := flag.String("prefix", "", "optional identifier prefix")
	domains := flag.String("domains", "", "optional comma-separated enum/domain/register allowlist")
	regs := flag.String("regs", "", "optional comma-separated register/enum allowlist inside freedreno domains")
	flag.Parse()

	if *inPath == "" {
		fmt.Fprintln(os.Stderr, "error: -in is required")
		os.Exit(2)
	}

	if *format == "khd-amd-asm" || *format == "khd-adreno-asm" {
		arch := "amd"
		if *format == "khd-adreno-asm" {
			arch = "adreno"
		}
		asmBytes, err := generateKhdFromAsmFiles(*inPath, arch, *prefix)
		if err != nil {
			fmt.Fprintf(os.Stderr, "error: %v\n", err)
			os.Exit(1)
		}
		if *outPath == "-" {
			_, _ = os.Stdout.Write(asmBytes)
			return
		}
		if err := os.WriteFile(*outPath, asmBytes, 0o644); err != nil {
			fmt.Fprintf(os.Stderr, "error writing %s: %v\n", *outPath, err)
			os.Exit(1)
		}
		return
	}

	f, err := os.Open(*inPath)
	if err != nil {
		fmt.Fprintf(os.Stderr, "error opening %s: %v\n", *inPath, err)
		os.Exit(1)
	}
	defer f.Close()

	allow := parseAllowList(*domains)
	allowRegs := parseAllowList(*regs)
	var spec *SpecOutput
	switch *format {
	case "freedreno":
		spec, err = parseFreedreno(f, *variant, *prefix, allow, allowRegs)
	case "genxml":
		spec, err = parseGenXML(f, *prefix, allow)
	case "amd-json":
		spec, err = parseAMDJSON(f, *prefix, allow)
	default:
		fmt.Fprintf(os.Stderr, "error: unsupported format %q\n", *format)
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}

	desc := fmt.Sprintf("%s (%s)", *format, filepath.Base(*inPath))
	if *variant != "" {
		desc += " variant=" + *variant
	}
	asmBytes := formatSapphireAsm(spec, desc)

	if *outPath == "-" {
		_, _ = os.Stdout.Write(asmBytes)
		return
	}
	if err := os.WriteFile(*outPath, asmBytes, 0o644); err != nil {
		fmt.Fprintf(os.Stderr, "error writing %s: %v\n", *outPath, err)
		os.Exit(1)
	}
}
