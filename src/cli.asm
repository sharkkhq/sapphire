// Clean-cut verb-first CLI parser for Sapphire

// Verb IDs (also bitmasks for option-verb compatibility)
VERB_NONE         = 0
VERB_BUILD        = 1
VERB_CHECK        = 2
VERB_ADVISE       = 4
VERB_DISASM       = 8
VERB_EXPAND       = 16
VERB_HELP         = 32
VERB_VERSION      = 64
VERB_STD_MANIFEST = 128
VERB_SIGN         = 256
VERB_VERIFY       = 512
VERB_INSPECT      = 1024
VERB_STATUS       = 2048
VERB_UPDATE       = 4096
VERB_TEST         = 8192
VERB_API          = 16384
VERB_QUERY        = 32768
VERB_SCAFFOLD     = 65536
VERB_FIX          = 131072
VERB_SERVE        = 262144
VERB_PROJECT      = 524288
VERB_PROVE        = 1048576
VERB_EXPORT       = 2097152
VERB_HELP_ALL     = 4194304
VERB_RUN = 8388608
VERB_FMT = 16777216
VERB_PLAN = 33554432

VB_BUILD = VERB_BUILD | VERB_RUN | VERB_PLAN
VB_CACHE = VERB_BUILD | VERB_RUN | VERB_CHECK | VERB_PROVE | VERB_PLAN | VERB_SERVE
VB_PASSES = VERB_BUILD | VERB_RUN | VERB_CHECK | VERB_PLAN

VB_ALL      = VERB_RUN | VERB_FMT | VERB_PLAN | 31 | VERB_TEST | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_SERVE | VERB_PROJECT | VERB_PROVE | VERB_EXPORT
VB_HELP     = VERB_RUN | VERB_FMT | VERB_PLAN | 991 | VERB_INSPECT | VERB_STATUS | VERB_UPDATE | VERB_TEST | VERB_API | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_SERVE | VERB_PROJECT | VERB_PROVE | VERB_EXPORT
VB_STD      = VERB_PLAN | VERB_RUN | VERB_FMT | 215 | VERB_STATUS | VERB_UPDATE | VERB_API | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_SERVE | VERB_PROJECT | VERB_PROVE | VERB_EXPORT
VB_ASM      = 23 | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_SERVE | VERB_PROJECT | VERB_PROVE | VERB_EXPORT
VB_COMPILE = VB_ASM | VERB_RUN | VERB_PLAN
VB_OUT = VB_BUILD | 281 | VERB_EXPORT
VB_REMAP    = 17    // BUILD | EXPAND
VB_ADV      = 6 | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_SERVE | VERB_PROJECT | VERB_PROVE
VB_TOML     = VERB_VERSION | VERB_INSPECT | VERB_STATUS
VB_JSON     = VERB_FMT | VERB_PLAN | VERB_CHECK | VERB_ADVISE | VERB_VERSION | VERB_TEST | VERB_API | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_SERVE | VERB_PROJECT | VERB_PROVE
VB_FILTER   = VERB_TEST | VERB_API
VB_SRCROOT  = VERB_STATUS | VERB_UPDATE
VB_MULTI    = VERB_QUERY | VERB_SCAFFOLD | VERB_SERVE | VERB_PROJECT | VERB_EXPORT

// Parse result codes
PARSE_OK       = 0
PARSE_HELP     = 1
PARSE_ERR      = 2
PARSE_HELP_ALL = 3

// Option IDs: 1..25 are boolean flags; 26..48 take a value
OPT_NONE             = 0
OPT_HELP             = 1
OPT_PRUNE            = 2
OPT_NO_PRUNE         = 3
OPT_CONTRACTS        = 4
OPT_EXPLAIN          = 5
OPT_INTENT           = 6
OPT_NO_SIMD          = 7
OPT_LINT             = 8
OPT_FMT              = 9
OPT_FIX              = 10
OPT_UNSAFE           = 11
OPT_DIFF             = 12
OPT_ALL_FILES        = 13
OPT_PIN_SAFE         = 14
OPT_NO_LINT          = 15
OPT_NO_FMT           = 16
OPT_TOML             = 17
OPT_WRITE            = 18
OPT_CHK_MAN          = 19
OPT_EMBED_SRC        = 20
OPT_DRY_RUN          = 21
OPT_VERIFY_CONTRACTS = 22
OPT_ALLOW_MAJOR      = 23
OPT_SIGN_MACHO       = 24
OPT_CHECK_UNEMITTED  = 25
OPT_FUZZ_COV         = 26
OPT_KEEP_TMP         = 27
OPT_FAILURES_ONLY    = 28
OPT_JSON             = 29
OPT_STD_PIN          = 30
OPT_FIX_CONTRACTS    = 31
OPT_MCP              = 32
OPT_EQUIV            = 33
OPT_CHECK_MEM        = 34
OPT_CHECK_ARITH      = 35
OPT_DLLEXPORT        = 36
OPT_FIRST_VAL        = 37
OPT_TARGET           = 37
OPT_GPU              = 38
OPT_EMIT             = 39
OPT_STD              = 40
OPT_INCLUDE          = 41
OPT_DEFINE           = 42
OPT_OUTPUT           = 43
OPT_DEFOGGER         = 44
OPT_MAP              = 45
OPT_LIST             = 46
OPT_DEPS             = 47
OPT_REMAP            = 48
OPT_HIDE             = 49
OPT_FORMAT           = 50
OPT_BITS             = 51
OPT_ORG              = 52
OPT_KEY              = 53
OPT_TRUST            = 54
OPT_PUBKEY           = 55
OPT_REQ_TRUST        = 56
OPT_SOURCE_ROOT      = 57
OPT_OUT_DIR          = 58
OPT_CONTRACT_STEPS   = 59
OPT_FILTER           = 60
OPT_QEMU             = 61
OPT_ONLY             = 62
OPT_PIN              = 63
OPT_BASE_DIR         = 64
OPT_SEARCH           = 65
OPT_PREFIX           = 66
OPT_IN               = 67
OPT_OUT              = 68
OPT_SAVE             = 69
OPT_LOCALS           = 70
OPT_HYDRO            = 71
OPT_FIELDS           = 72
OPT_LAYOUT           = 73
OPT_LAYER            = 74
OPT_REGIONS          = 75
OPT_OPT              = 76
OPT_OPT_EQUIV        = 77
OPT_BMC              = 78
OPT_EMIT_SMT         = 79
OPT_SOLVER           = 80
OPT_TIMEOUT          = 81
OPT_HEADER           = 82
OPT_DEF              = 83
OPT_EMIT_ASM         = 84
OPT_FREESTANDING     = 85
OPT_ALLOW_NON_C_ABI  = 86
OPT_HELP_ALL         = 87
OPT_DEBUG            = 88
OPT_PROVE            = 89
OPT_FMT_ONLY         = 90
OPT_PROFILE          = 91
OPT_CHECK_CT         = 92
OPT_ALLOW_CONTRACT_VIOLATIONS = 93
OPT_LINK_REPORT      = 94
OPT_TRANS_VAL        = 95
OPT_NO_CACHE         = 96
OPT_FORCE_ALL_PASSES = 97
OPT_CACHE_DIR        = 98
OPT_JOBS             = 99
OPT_NO_LEGACY_HYDRO_TEXT = 100
OPT_CROSS_CHECK      = 102
OPT_EMIT_VAPOR       = 103
OPT_SOLVER_BUDGET    = 104
OPT_NO_IMAGE_CACHE   = 105
OPT_CACHE_REPORT     = 106
OPT_OPT_STATS        = 107
OPT_OPT_DISABLE      = 108
OPT_OPT_ONLY         = 109
OPT_ALL              = 110

// Option descriptor flags
OF_VAL   = 1
OF_GLUED = 2

// CliCfg.flags bits
CFGF_TOML             = 1
CFGF_WRITE            = 2
CFGF_CHECK            = 4
CFGF_DRY_RUN          = 8
CFGF_VERIFY_CONTRACTS = 16
CFGF_ALLOW_MAJOR      = 32
CFGF_SIGN_MACHO       = 64
CFGF_KEEP_TMP         = 128
CFGF_JSON             = 256
CFGF_MCP              = 512
CFGF_NO_STDOUT        = 1024
CFGF_FREESTANDING     = 2048
CFGF_ALLOW_NON_C_ABI  = 4096
CFGF_NO_PRUNE         = 8192
CFGF_DEBUG            = 16384
CFGF_PROVE            = 32768
CFGF_FMT_ONLY         = 65536
CFGF_EXP_TARGET       = 131072
CFGF_EXP_OPT          = 262144
CFGF_EXP_PRUNE        = 524288
CFGF_EXP_GPU          = 1048576
CFGF_EXP_EMIT         = 2097152
CFGF_EXP_PROFILE      = 4194304
CFGF_ALLOW_CONTRACT_VIOLATIONS = 8388608
CFGF_ALL              = 16777216

// Every concrete profile plus the two raw architecture targets.
TARGET_COUNT = sapphire.ABI_COUNT + 2
struct CliCfg
	in_path:       u64
	out_path:      u64
	bits_explicit: u64
	verb:          u64
	ntargets:      u64
	targets:       u64[TARGET_COUNT]
	flags:         u64
	key_path:      u64
	trust_str:     u64
	source_root:   u64
	out_dir:       u64
	pos_args:      u64
	pos_len:       u64
	pos_cap:       u64
	opt_in:        u64
	opt_out:       u64
	opt_save:      u64
	opt_locals:    u64
	opt_hydro:     u64
	opt_fields:    u64
	opt_layout:    u64
	opt_layer:     u64
	opt_regions:   u64
	prove_flags:   u64
	opt_equiv:     u64
	bmc_k:         u64
	emit_smt:      u64
	solver_path:   u64
	timeout_ms:    u64
	opt_header:    u64
	opt_def:       u64
	opt_emit_asm:  u64
	run_argc: u64
	run_argv: u64
end
assert CliCfg.SIZE == 264 + TARGET_COUNT * 8

CFG_IN          = CliCfg.in_path
CFG_OUT         = CliCfg.out_path
CFG_BITS_EXP    = CliCfg.bits_explicit
CFG_VERB        = CliCfg.verb
CFG_NTARGETS    = CliCfg.ntargets
CFG_TARGETS     = CliCfg.targets
CFG_FLAGS       = CliCfg.flags
CFG_KEY         = CliCfg.key_path
CFG_TRUST       = CliCfg.trust_str
CFG_SOURCE_ROOT = CliCfg.source_root
CFG_OUT_DIR     = CliCfg.out_dir
CFG_POS_ARGS    = CliCfg.pos_args
CFG_POS_LEN     = CliCfg.pos_len
CFG_POS_CAP     = CliCfg.pos_cap
CFG_OPT_IN      = CliCfg.opt_in
CFG_OPT_OUT     = CliCfg.opt_out
CFG_OPT_SAVE    = CliCfg.opt_save
CFG_OPT_LOCALS  = CliCfg.opt_locals
CFG_OPT_HYDRO   = CliCfg.opt_hydro
CFG_OPT_FIELDS  = CliCfg.opt_fields
CFG_OPT_LAYOUT  = CliCfg.opt_layout
CFG_OPT_LAYER   = CliCfg.opt_layer
CFG_OPT_REGIONS = CliCfg.opt_regions
CFG_PROVE_FLAGS = CliCfg.prove_flags
CFG_OPT_EQUIV   = CliCfg.opt_equiv
CFG_BMC_K       = CliCfg.bmc_k
CFG_EMIT_SMT    = CliCfg.emit_smt
CFG_SOLVER       = CliCfg.solver_path
CFG_TIMEOUT      = CliCfg.timeout_ms
CFG_OPT_HEADER   = CliCfg.opt_header
CFG_OPT_DEF      = CliCfg.opt_def
CFG_OPT_EMIT_ASM = CliCfg.opt_emit_asm
CFG_RUN_ARGC = CliCfg.run_argc
CFG_RUN_ARGV = CliCfg.run_argv
CFG_SIZE         = CliCfg.SIZE

// ============================================================================
// Contracts
// ============================================================================

contract print_usage
	inputs    abi.arg0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end
contract print_verb_help
	inputs abi.arg0, abi.arg1
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end
contract print_usage_all
	inputs    abi.arg0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end
contract resolve_verb
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract apply_profile
	inputs    abi.arg0, state
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract _parse_pos_u64_strict
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract parse_target_first
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract ends_with_asm
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract apply_toml_defaults
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract apply_toml_bin_defaults
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract _apply_toml_defaults_inner
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract should_build_all_bins
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract apply_asm_val_opt
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _parse_opt_pass_bit
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract apply_extra_val_opt
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract parse_verb_args
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract parse_verb
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 64
	stack_net 0
end

contract match_long_opt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract is_valid_target
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract parse_target
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 112
	stack_net 0
end

contract parse_target_list
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract parse_gpu
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 64
	stack_net 0
end

contract add_adv_hide
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract add_only_syms
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract add_cli_pin
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract push_pos_arg
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract lookup_opt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// ============================================================================
// Implementations
// ============================================================================

align 4
// print_usage(arg0=fd)
print_usage:
	do
		let a1 @ abi.arg1
		frame save abi.lr, align 16
			addr.near @a1, msg_usage
			invoke sys.write_cstr
		end
		ret
	end

align 4
// print_verb_help(arg0=fd, arg1=verb)
print_verb_help:
	do
		let verb @ abi.arg1, base @ abi.arg2, row @ abi.t0, mask @ abi.t1
		frame save abi.lr, align 16
			addr.near @base, help_tbl
			row = base
			mask = mem64[row]
			while mask ~= 0 do
				mask &= verb
				if mask ~= 0 then
					break
				end
				row += 16
				mask = mem64[row]
			end
			verb = mem64[row + 8]
			verb += base
			invoke sys.write_cstr
		end
		ret
	end

align 4
// print_usage_all(arg0=fd)
print_usage_all:
	do
		let a1 @ abi.arg1
		frame save abi.lr, align 16
			addr.near @a1, msg_usage_all
			invoke sys.write_cstr
		end
		ret
	end

align 4
// resolve_verb(arg0=argc, arg1=argv) -> ret0=VERB_*, ret1=shift (0 or 1)
// Handles grouped primary verbs (`exe <subcmd>`, `inspect <api|abi|ident|symbol|state|scope|disasm>`, `new`, `--help-all`)
// while keeping all legacy top-level verbs 100% compatible.
resolve_verb:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let argc @ abi.s0, argv @ abi.s1, arg1s @ abi.s2, arg2s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			argc = a0
			argv = a1
			arg1s = mem64[argv + 8]
			arg2s = 0
			if argc >=s 3 then
				arg2s = mem64[argv + 16]
			end

			// --help-all
			a0 = arg1s
			addr.near @a1, str_v_help_all
			invoke sys.streq
			if r0 ~= 0 then
				movi @r0, VERB_HELP_ALL
				r1 = 0
				goto .rv_ret
			end

			// `new` -> VERB_SCAFFOLD
			a0 = arg1s
			addr.near @a1, str_v_new
			invoke sys.streq
			if r0 ~= 0 then
				movi @r0, VERB_SCAFFOLD
				r1 = 0
				goto .rv_ret
			end

			// `exe <sign|verify|inspect|status|update>`
			a0 = arg1s
			addr.near @a1, str_v_exe
			invoke sys.streq
			if r0 ~= 0 then
				if arg2s == 0 then
					r0 = VERB_NONE
					r1 = 0
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_sign
				invoke sys.streq
				if r0 ~= 0 then
					r0 = VERB_SIGN
					r1 = 1
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_verify
				invoke sys.streq
				if r0 ~= 0 then
					r0 = VERB_VERIFY
					r1 = 1
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_inspect
				invoke sys.streq
				if r0 ~= 0 then
					r0 = VERB_INSPECT
					r1 = 1
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_status
				invoke sys.streq
				if r0 ~= 0 then
					r0 = VERB_STATUS
					r1 = 1
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_update
				invoke sys.streq
				if r0 ~= 0 then
					r0 = VERB_UPDATE
					r1 = 1
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_h
				invoke sys.streq
				if r0 == 0 then
					a0 = arg2s
					addr.near @a1, str_v_help
					invoke sys.streq
				end
				if r0 ~= 0 then
					// Leave the help option for the grouped EXE help page.
					r0 = VERB_SIGN
					r1 = 0
					goto .rv_ret
				end
				a0 = arg2s
				addr.near @a1, str_v_help_all
				invoke sys.streq
				if r0 ~= 0 then
					movi @r0, VERB_HELP_ALL
					r1 = 1
					goto .rv_ret
				end
				r0 = VERB_NONE
				r1 = 0
				goto .rv_ret
			end

			// `inspect <plan|api|disasm|disassemble|abi|ident|symbol|state|scope>` vs legacy `inspect <file.exe>`
			a0 = arg1s
			addr.near @a1, str_v_inspect
			invoke sys.streq
			if r0 ~= 0 then
				if arg2s ~= 0 then
					a0 = arg2s
					addr.near @a1, str_v_plan
					invoke sys.streq
					if r0 ~= 0 then
						movi @r0, VERB_PLAN
						r1 = 1
						goto .rv_ret
					end
					a0 = arg2s
					addr.near @a1, str_v_api
					invoke sys.streq
					if r0 ~= 0 then
						movi @r0, VERB_API
						r1 = 1
						goto .rv_ret
					end
					a0 = arg2s
					addr.near @a1, str_v_disasm2
					invoke sys.streq
					if r0 == 0 then
						a0 = arg2s
						addr.near @a1, str_v_disasm1
						invoke sys.streq
					end
					if r0 ~= 0 then
						r0 = VERB_DISASM
						r1 = 1
						goto .rv_ret
					end
					a0 = arg2s
					addr.near @a1, str_q_abi
					invoke sys.streq
					if r0 == 0 then
						a0 = arg2s
						addr.near @a1, str_q_ident
						invoke sys.streq
					end
					if r0 == 0 then
						a0 = arg2s
						addr.near @a1, str_q_symbol
						invoke sys.streq
					end
					if r0 == 0 then
						a0 = arg2s
						addr.near @a1, str_q_state
						invoke sys.streq
					end
					if r0 == 0 then
						a0 = arg2s
						addr.near @a1, str_q_scope
						invoke sys.streq
					end
					if r0 == 0 then
						a0 = arg2s
						addr.near @a1, str_q_cost
						invoke sys.streq
					end
					if r0 ~= 0 then
						// Keep argv[2] as pos_args[0] for query.run_query_cmd!
						movi @r0, VERB_QUERY
						r1 = 0
						goto .rv_ret
					end
				end
				r0 = VERB_INSPECT
				r1 = 0
				goto .rv_ret
			end

			a0 = arg1s
			invoke parse_verb
			r1 = 0
			.rv_ret:
		end
		ret
	end

contract capture_solver_env
	inputs abi.arg0, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_net 0
end

align 4
capture_solver_env:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			ret
		end
		.cse_next:
		a2 = mem64[a0]
		if a2 == 0 then
			ret
		end
		a1 = a2
		addr.near @t0, solver_env_key
		.cse_k1:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 ~= 0 then
					mem64[state + sapphire.ST_TOOLS_UNOWN] = a1
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try2
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try2
		end
		t0 += 1
		a1 += 1
		goto .cse_k1

		.cse_try2:
		a1 = mem64[a0]
		addr.near @t0, cache_dir_env_key
		.cse_k2:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 ~= 0 then
					t1 = mem64[state + sapphire.ST_CACHE_DIR]
					if t1 == 0 then
						mem64[state + sapphire.ST_CACHE_DIR] = a1
					end
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try3
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try3
		end
		t0 += 1
		a1 += 1
		goto .cse_k2

		.cse_try3:
		a1 = mem64[a0]
		addr.near @t0, sched_rev_env_key
		.cse_k3:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 == '1' then
					a2:32 = mem8[a1 + 1]
					if a2:32 == 0 then
						t1 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t1 |= sapphire.CACHEF_SCHED_REVERSE
						mem64[state + sapphire.ST_CACHE_FLAGS] = t1
					end
				end
			end
			a0 += 8
			goto .cse_next
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try4
		end
		t0 += 1
		a1 += 1
		goto .cse_k3

		.cse_try4:
		a1 = mem64[a0]
		addr.near @t0, no_legacy_hydro_env_key
		.cse_k4:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 == '1' then
					a2:32 = mem8[a1 + 1]
					if a2:32 == 0 then
						t1 = sapphire.HYDRO_LOWER_DIRECT_STRICT
						mem64[state + sapphire.ST_HYDRO_LOWER_MODE] = t1
					end
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try6
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try6
		end
		t0 += 1
		a1 += 1
		goto .cse_k4

		.cse_try6:
		a1 = mem64[a0]
		addr.near @t0, lower_stats_env_key
		.cse_k6:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 == '1' then
					a2:32 = mem8[a1 + 1]
					if a2:32 == 0 then
						t1 = mem64[state + sapphire.ST_LOWER_STATS_FLAGS]
						t1 |= 1
						mem64[state + sapphire.ST_LOWER_STATS_FLAGS] = t1
					end
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try7
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try7
		end
		t0 += 1
		a1 += 1
		goto .cse_k6

		.cse_try7:
		a1 = mem64[a0]
		addr.near @t0, cross_check_env_key
		.cse_k7:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 ~= 0 then
					t1 = mem64[state + sapphire.ST_CROSS_CHECK]
					if t1 == 0 then
						mem64[state + sapphire.ST_CROSS_CHECK] = a1
					end
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try8
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try8
		end
		t0 += 1
		a1 += 1
		goto .cse_k7

		.cse_try8:
		a1 = mem64[a0]
		addr.near @t0, solver_budget_env_key
		.cse_k8:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 >=u '0' then
					if a2:32 <=u '9' then
						t0 = 0
						.cse_bud_lp:
						a2:32 = mem8[a1]
						if a2:32 == 0 then
							if t0 ~= 0 then
								t1 = mem64[state + sapphire.ST_SOLVER_BUDGET]
								if t1 == 0 then
									mem64[state + sapphire.ST_SOLVER_BUDGET] = t0
								end
							end
							goto .cse_bud_done
						end
						if a2:32 <u '0' then
							goto .cse_bud_done
						end
						if a2:32 >u '9' then
							goto .cse_bud_done
						end
						a2 -= '0'
						movi @t1, 0x1999999999999999
						if t0 >u t1 then
							goto .cse_bud_done
						end
						if t0 == t1 then
							if a2 >u 5 then
								goto .cse_bud_done
							end
						end
						t1 = t0
						t0 <<= 3
						t1 <<= 1
						t0 += t1
						t0 += a2
						a1 += 1
						goto .cse_bud_lp
					end
				end
				.cse_bud_done:
			end
			a0 += 8
			goto .cse_next
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try9
		end
		t0 += 1
		a1 += 1
		goto .cse_k8

		.cse_try9:
		a1 = mem64[a0]
		addr.near @t0, no_image_cache_env_key
		.cse_k9:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 == '1' then
					a2:32 = mem8[a1 + 1]
					if a2:32 == 0 then
						t1 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t1 |= sapphire.CACHEF_NO_IMG_CACHE
						mem64[state + sapphire.ST_CACHE_FLAGS] = t1
					end
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try11
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try11
		end
		t0 += 1
		a1 += 1
		goto .cse_k9

		.cse_try11:
		a1 = mem64[a0]
		addr.near @t0, no_hydro_iface_env_key
		.cse_k11:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 == '1' then
					a2:32 = mem8[a1 + 1]
					if a2:32 == 0 then
						t1 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t1 |= sapphire.CACHEF_NO_HYDRO_IFACE
						mem64[state + sapphire.ST_CACHE_FLAGS] = t1
					end
				end
				a0 += 8
				goto .cse_next
			end
			goto .cse_try10
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			goto .cse_try10
		end
		t0 += 1
		a1 += 1
		goto .cse_k11

		.cse_try10:
		a1 = mem64[a0]
		addr.near @t0, cache_report_env_key
		.cse_k10:
		t1:32 = mem8[t0]
		if t1:32 == 0 then
			a2:32 = mem8[a1]
			if a2:32 == '=' then
				a1 += 1
				a2:32 = mem8[a1]
				if a2:32 == '1' then
					a2:32 = mem8[a1 + 1]
					if a2:32 == 0 then
						t1 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t1 |= sapphire.CACHEF_REPORT
						mem64[state + sapphire.ST_CACHE_FLAGS] = t1
					end
				end
			end
			a0 += 8
			goto .cse_next
		end
		a2:32 = mem8[a1]
		if t1:32 ~= a2:32 then
			a0 += 8
			goto .cse_next
		end
		t0 += 1
		a1 += 1
		goto .cse_k10
	end
solver_env_key: byte "SAPPHIRE_SOLVER", 0
cache_dir_env_key: byte "SAPPHIRE_CACHE_DIR", 0
sched_rev_env_key: byte "SAPPHIRE_SCHED_REVERSE", 0
no_legacy_hydro_env_key: byte "SAPPHIRE_NO_LEGACY_HYDRO_TEXT", 0
lower_stats_env_key: byte "SAPPHIRE_LOWER_STATS", 0
cross_check_env_key: byte "SAPPHIRE_CROSS_CHECK", 0
solver_budget_env_key: byte "SAPPHIRE_SOLVER_BUDGET", 0
no_image_cache_env_key: byte "SAPPHIRE_NO_IMAGE_CACHE", 0
cache_report_env_key: byte "SAPPHIRE_CACHE_REPORT", 0
no_hydro_iface_env_key: byte "SAPPHIRE_NO_HYDRO_IFACE", 0

align 4
// _parse_pos_u64_strict(arg0=cstr) -> ret0=val(>0), ret1=ok(1/0)
// Strict decimal u64 parser: rejects empty, non-digits, 0, and > UINT64_MAX.
_parse_pos_u64_strict:
	do
		let s @ abi.arg0, c @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		assert_distinct r0, r1
		assert_distinct s, r1
		if s == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		c:32 = mem8[s]
		if c:32 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t0 = 0
		.ppu_lp:
		c:32 = mem8[s]
		if c:32 == 0 then
			if t0 == 0 then
				r0 = 0
				r1 = 0
				ret
			end
			r0 = t0
			r1 = 1
			ret
		end
		if c:32 <u '0' then
			r0 = 0
			r1 = 0
			ret
		end
		if c:32 >u '9' then
			r0 = 0
			r1 = 0
			ret
		end
		c -= '0'
		movi @t1, 0x1999999999999999
		if t0 >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		if t0 == t1 then
			if c >u 5 then
				r0 = 0
				r1 = 0
				ret
			end
		end
		t1 = t0
		t0 <<= 3
		t1 <<= 1
		t0 += t1
		t0 += c
		s += 1
		goto .ppu_lp
	end

align 4
// apply_profile(arg0=prof_id: 1=fast, 2=strict, 3=stdlib, 4=verified)
apply_profile:
	do
		let pid @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		mem64[state + sapphire.ST_CHK_PROFILE] = pid
		t0 = mem64[state + sapphire.ST_ADV_FLAGS]
		if pid == toml.CHK_PROF_FAST then
			t0 |= sapphire.ADVF_CONTRACTS
		elseif pid == toml.CHK_PROF_STRICT then
			movi @t1, sapphire.ADVF_CONTRACTS | sapphire.ADVF_LINT | sapphire.ADVF_FMT | sapphire.ADVF_PIN_SAFE
			t0 |= t1
		elseif pid == toml.CHK_PROF_STDLIB then
			movi @t1, sapphire.ADVF_CONTRACTS | sapphire.ADVF_LINT | sapphire.ADVF_FMT | sapphire.ADVF_PIN_SAFE | sapphire.ADVF_CHECK_UNEMITTED | sapphire.ADVF_STD_PIN
			t0 |= t1
		elseif pid == toml.CHK_PROF_VERIFIED then
			movi @t1, sapphire.ADVF_STRICT | sapphire.ADVF_CONTRACTS
			t0 |= t1
		end
		mem64[state + sapphire.ST_ADV_FLAGS] = t0
		ret
	end

align 4
// parse_target_first(arg0=csv_cstr) -> ret0=canonical_or_0
// Parses the first comma-separated target from csv_cstr.
parse_target_first:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(tok: u8[32]), align 16
			p = a0
			n = 0
			addr_stack @a0, frame.tok
			repeat
				t0:32 = mem8[p]
				if t0:32 == 0 then
					break
				end
				if t0:32 == ',' then
					break
				end
				if n >=s 31 then
					r0 = 0
					goto .ptf_ret
				end
				mem8[a0 + n] = t0:32
				n += 1
				p += 1
			until t0:32 == 0
			if n == 0 then
				r0 = 0
				goto .ptf_ret
			end
			t1 = 0
			mem8[a0 + n] = t1:32
			invoke parse_target
			.ptf_ret:
		end
		ret
	end

align 4
// ends_with_asm(arg0=cstr) -> ret0=1 if cstr ends with ".asm", else 0
ends_with_asm:
	do
		let s @ abi.arg0, n @ abi.arg1, c @ abi.t0, r0 @ abi.ret0
		n = 0
		repeat
			c:32 = mem8[s + n]
			if c:32 == 0 then
				break
			end
			n += 1
		until c:32 == 0
		if n <s 4 then
			r0 = 0
			ret
		end
		s += n
		s -= 4
		c:32 = mem8[s]
		if c:32 ~= '.' then
			r0 = 0
			ret
		end
		c:32 = mem8[s + 1]
		if c:32 ~= 'a' then
			r0 = 0
			ret
		end
		c:32 = mem8[s + 2]
		if c:32 ~= 's' then
			r0 = 0
			ret
		end
		c:32 = mem8[s + 3]
		if c:32 ~= 'm' then
			r0 = 0
			ret
		end
		r0 = 1
		ret
	end

align 4
// should_build_all_bins(arg0=verb, arg1=cfg) -> ret0=0 (single) | 1 (multi-bin) | 2 (usage err)
should_build_all_bins:
	do
		let verb @ abi.arg0, cfg @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = mem64[cfg + CFG_FLAGS]
			movi @t1, CFGF_ALL
			t0 &= t1
			if t0 ~= 0 then
				t0 = mem64[cfg + CFG_IN]
				if t0 ~= 0 then
					verb = 2
					addr.near @cfg, msg_all_input
					invoke sys.write_cstr
					r0 = 2
					goto .sba_ret
				end
				t0 = mem64[state + sapphire.ST_BIN_LEN]
				if t0 == 0 then
					verb = 2
					addr.near @cfg, msg_all_empty
					invoke sys.write_cstr
					r0 = 2
					goto .sba_ret
				end
				r0 = 1
				goto .sba_ret
			end
			movi @t0, VERB_PLAN
			if verb == VERB_BUILD then
				goto .sba_auto
			end
			if verb == t0 then
				.sba_auto:
				t0 = mem64[cfg + CFG_IN]
				if t0 == 0 then
					t0 = mem64[state + sapphire.ST_PROJ_DEFAULT]
					if t0 == 0 then
						t0 = mem64[state + sapphire.ST_BIN_LEN]
						if t0 >u 1 then
							r0 = 1
							goto .sba_ret
						end
					end
				end
			end
			r0 = 0
			.sba_ret:
		end
		ret
	end

align 4
// apply_toml_defaults(arg0=verb, arg1=cfg) -> ret0=0 (ok) | 1 (err) | 2 (usage err)
// Applies [bin.<name>] (for build), [project], [check] defaults from sapphire.toml, and --debug auto-sidecar.
apply_toml_defaults:
	do
		let a2 @ abi.arg2
		a2 = 0
		tail_invoke _apply_toml_defaults_inner
	end

align 4
// apply_toml_bin_defaults(arg0=verb, arg1=cfg, arg2=bin_ptr) -> ret0=0 (ok) | 1 (err) | 2 (usage err)
apply_toml_bin_defaults:
	do
		tail_invoke _apply_toml_defaults_inner
	end

align 4
// _apply_toml_defaults_inner(arg0=verb, arg1=cfg, arg2=forced_bin) -> ret0=0 (ok) | 1 (err) | 2 (usage err)
_apply_toml_defaults_inner:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let verb @ abi.s0, cfg @ abi.s1, bin @ abi.s2, out_p @ abi.s3, slen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(from_conv: u64, hydro_path: u64, asm_path: u64), align 16
			verb = a0
			cfg = a1
			bin = a2
			t0 = 0
			mem64[stack + frame.from_conv] = t0
			mem64[stack + frame.hydro_path] = t0
			mem64[stack + frame.asm_path] = t0

			movi @t0, VERB_RUN
			if verb == t0 then
				t0 = mem64[cfg + CFG_FLAGS]
				movi @t1, CFGF_EXP_TARGET
				t0 &= t1
				if t0 == 0 then
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == 0 then
						addr.near @a0, str_host_abi
						invoke parse_target
					end
				end
			end
			movi @t0, VERB_RUN | VERB_PLAN
			t0 &= verb
			if t0 ~= 0 then
				verb = VERB_BUILD
			end
			movi @t0, VERB_FMT | VERB_PROVE
			t0 &= verb
			if t0 ~= 0 then
				t0 = mem64[cfg + CFG_IN]
				if t0 == 0 then
					a0 = mem64[state + sapphire.ST_PROJ_DEFAULT]
					if a0 ~= 0 then
						invoke toml.find_bin
						if r0 ~= 0 then
							t0 = mem64[r0 + toml.BT_ENTRY]
							if t0 ~= 0 then
								mem64[cfg + CFG_IN] = t0
							end
						end
					else
						t0 = mem64[state + sapphire.ST_BIN_LEN]
						if t0 == 1 then
							t0 = mem64[state + sapphire.ST_BIN_TBL]
							t0 = mem64[t0 + toml.BT_ENTRY]
							mem64[cfg + CFG_IN] = t0
						end
					end
				end
			end

			// Discover the conventional paths once for build, fmt and prove.
			if bin == 0 then
				t0 = mem64[cfg + CFG_IN]
				if t0 == 0 then
					t0 = mem64[state + sapphire.ST_BIN_LEN]
					if t0 == 0 then
						t0 = mem64[state + sapphire.ST_PROJ_DEFAULT]
						if t0 == 0 then
							movi @t0, VERB_BUILD | VERB_FMT | VERB_PROVE
							t0 &= verb
							if t0 ~= 0 then
								movi @t0, VERB_FMT
								if verb ~= t0 then
									a0 = mem64[state + sapphire.ST_PROJ_ROOT]
									if a0 ~= 0 then
										addr.near @a1, str_conv_hydro
										invoke sys.path_join
										out_p = r0
									else
										addr.near @out_p, str_conv_hydro
									end
									a0 = out_p
									invoke sys.file_exists
									if r0 ~= 0 then
										mem64[stack + frame.hydro_path] = out_p
									end
								end
								a0 = mem64[state + sapphire.ST_PROJ_ROOT]
								if a0 ~= 0 then
									addr.near @a1, str_conv_asm
									invoke sys.path_join
									out_p = r0
								else
									addr.near @out_p, str_conv_asm
								end
								a0 = out_p
								invoke sys.file_exists
								if r0 ~= 0 then
									mem64[stack + frame.asm_path] = out_p
								end
							end
						end
					end
				end
			end
			movi @t0, VERB_FMT | VERB_PROVE
			t0 &= verb
			if t0 ~= 0 then
				t0 = mem64[cfg + CFG_IN]
				if t0 == 0 then
					t0 = mem64[stack + frame.asm_path]
					if t0 == 0 then
						t0 = mem64[stack + frame.hydro_path]
					end
					if t0 ~= 0 then
						mem64[cfg + CFG_IN] = t0
					end
				end
			end

			movi @t0, VERB_FMT
			if verb == t0 then
				movi @verb, VERB_FIX
			end

			// 1. Resolve [bin.<name>] / [project].default / conventional src/main.{hydro,asm}
			if verb == VERB_BUILD then
				if bin == 0 then
				t0 = mem64[cfg + CFG_IN]
				if t0 == 0 then
					a0 = mem64[state + sapphire.ST_PROJ_DEFAULT]
					if a0 ~= 0 then
						invoke toml.find_bin
						bin = r0
						if bin == 0 then
							a0 = 2
							addr.near @a1, msg_bad_default
							invoke sys.write_cstr
							r0 = 1
							goto .atd_ret
						end
					else
						t1 = mem64[state + sapphire.ST_BIN_LEN]
						if t1 == 1 then
							bin = mem64[state + sapphire.ST_BIN_TBL]
						elseif t1 >u 1 then
							a0 = 2
							addr.near @a1, msg_multi_bin
							invoke sys.write_cstr
							slen = 0
							t1 = mem64[state + sapphire.ST_BIN_LEN]
							while slen <u t1 do
								a0 = slen
								invoke toml.get_bin_at
								if r0 ~= 0 then
									out_p = mem64[r0 + toml.BT_NAME]
									if out_p ~= 0 then
										a0 = 2
										addr.near @a1, msg_bin_indent
										invoke sys.write_cstr
										a0 = 2
										a1 = out_p
										invoke sys.write_cstr
										a0 = 2
										addr.near @a1, msg_nl
										invoke sys.write_cstr
									end
								end
								slen += 1
								t1 = mem64[state + sapphire.ST_BIN_LEN]
							end
							r0 = 2
							goto .atd_ret
						else
							// No [bin.*] declared: choose one conventional entry.
							t0 = mem64[stack + frame.hydro_path]
							t1 = mem64[stack + frame.asm_path]
							if t0 ~= 0 then
								if t1 ~= 0 then
									a0 = 2
									addr.near @a1, msg_both_conv
									invoke sys.write_cstr
									r0 = 2
									goto .atd_ret
								end
								mem64[cfg + CFG_IN] = t0
							elseif t1 ~= 0 then
								mem64[cfg + CFG_IN] = t1
							else
								a0 = 2
								addr.near @a1, msg_missing_in
								invoke sys.write_cstr
								r0 = 2
								goto .atd_ret
							end
							t0 = 1
							mem64[stack + frame.from_conv] = t0
						end
					end
				else
					// Existing file on disk (or '-') wins over [bin.<name>]
					a0 = t0
					invoke sys.file_exists
					if r0 == 0 then
						a0 = mem64[cfg + CFG_IN]
						invoke toml.find_bin
						bin = r0
						if bin == 0 then
							t1 = mem64[state + sapphire.ST_BIN_LEN]
							if t1 >u 0 then
								a0 = mem64[cfg + CFG_IN]
								invoke ends_with_asm
								if r0 == 0 then
									a0 = mem64[cfg + CFG_IN]
									invoke hydro_paths.ends_with_hydro
									if r0 == 0 then
										t0 = mem64[cfg + CFG_IN]
										t0:32 = mem8[t0]
										if t0:32 ~= '-' then
											a0 = 2
											addr.near @a1, msg_unk_bin
											invoke sys.write_cstr
											a0 = 2
											a1 = mem64[cfg + CFG_IN]
											invoke sys.write_cstr
											a0 = 2
											addr.near @a1, msg_avail_bins
											invoke sys.write_cstr
											slen = 0
											t1 = mem64[state + sapphire.ST_BIN_LEN]
											while slen <u t1 do
												a0 = slen
												invoke toml.get_bin_at
												if r0 ~= 0 then
													out_p = mem64[r0 + toml.BT_NAME]
													if out_p ~= 0 then
														a0 = 2
														addr.near @a1, msg_bin_indent
														invoke sys.write_cstr
														a0 = 2
														a1 = out_p
														invoke sys.write_cstr
														a0 = 2
														addr.near @a1, msg_nl
														invoke sys.write_cstr
													end
												end
												slen += 1
												t1 = mem64[state + sapphire.ST_BIN_LEN]
											end
											r0 = 2
											goto .atd_ret
										end
									end
								end
							end
						end
					end
				end
				end
			end

			if bin ~= 0 then
					t0 = mem64[bin + toml.BT_ENTRY]
					if t0 == 0 then
						a0 = 2
						addr.near @a1, msg_missing_in
						invoke sys.write_cstr
						r0 = 2
						goto .atd_ret
					end
					mem64[cfg + CFG_IN] = t0

					t0 = mem64[cfg + CFG_OUT]
					if t0 == 0 then
						t1 = mem64[bin + toml.BT_OUT]
						if t1 ~= 0 then
							mem64[cfg + CFG_OUT] = t1
						end
					end

					t0 = mem64[cfg + CFG_FLAGS]
					movi @t1, CFGF_EXP_TARGET
					t0 &= t1
					if t0 == 0 then
						a0 = mem64[bin + toml.BT_TARGETS]
						if a0 ~= 0 then
							invoke parse_target_first
							if r0 == 0 then
								a0 = 2
								addr.near @a1, msg_bad_target
								invoke sys.write_cstr
								r0 = 1
								goto .atd_ret
							end
							t0 = mem64[cfg + CFG_FLAGS]
							movi @t1, CFGF_EXP_TARGET
							t0 |= t1
							mem64[cfg + CFG_FLAGS] = t0
						end
					end

					t0 = mem64[cfg + CFG_FLAGS]
					movi @t1, CFGF_EXP_OPT
					t0 &= t1
					if t0 == 0 then
						a1 = mem64[bin + toml.BT_OPT]
						if a1 ~= 0 then
							a0 = OPT_OPT
							a2 = cfg
							invoke apply_extra_val_opt
							if r0 ~= PARSE_OK then
								r0 = 1
								goto .atd_ret
							end
						end
					end

					t0 = mem64[cfg + CFG_FLAGS]
					movi @t1, CFGF_EXP_PRUNE
					t0 &= t1
					if t0 == 0 then
						t1 = mem64[bin + toml.BT_PRUNE]
						if t1 >=s 0 then
							mem64[state + sapphire.ST_GC_ENABLED] = t1
							t0 = mem64[cfg + CFG_FLAGS]
							movi @t1, CFGF_EXP_PRUNE
							t0 |= t1
							mem64[cfg + CFG_FLAGS] = t0
						end
					end

					t0 = mem64[cfg + CFG_FLAGS]
					movi @t1, CFGF_EXP_GPU
					t0 &= t1
					if t0 == 0 then
						a1 = mem64[bin + toml.BT_GPU]
						if a1 ~= 0 then
							a0 = OPT_GPU
							a2 = cfg
							invoke apply_asm_val_opt
							if r0 ~= PARSE_OK then
								r0 = 1
								goto .atd_ret
							end
						end
					end

					t0 = mem64[cfg + CFG_FLAGS]
					movi @t1, CFGF_EXP_EMIT
					t0 &= t1
					if t0 == 0 then
						a1 = mem64[bin + toml.BT_EMIT]
						if a1 ~= 0 then
							a0 = OPT_EMIT
							a2 = cfg
							invoke apply_asm_val_opt
							if r0 ~= PARSE_OK then
								r0 = 1
								goto .atd_ret
							end
						end
					end

					a0 = mem64[bin + toml.BT_INCLUDE]
					if a0 ~= 0 then
						invoke toml.apply_include_csv
					end

					t0 = mem64[bin + toml.BT_SIDECAR]
					if t0 == 1 then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_DEBUG
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
					end
			end

			// 2. Inherit [project] defaults when omitted on CLI
			t0 = mem64[cfg + CFG_FLAGS]
			movi @t1, CFGF_EXP_TARGET
			t0 &= t1
			if t0 == 0 then
				a0 = mem64[state + sapphire.ST_PROJ_TARGETS]
				if a0 ~= 0 then
					movi @t1, VERB_CHECK | VERB_FIX | VERB_PROVE
					t0 = verb
					t0 &= t1
					if t0 ~= 0 then
						a1 = cfg
						invoke parse_target_list
					else
						invoke parse_target_first
					end
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_target
						invoke sys.write_cstr
						r0 = 1
						goto .atd_ret
					end
					t0 = mem64[cfg + CFG_FLAGS]
					movi @t1, CFGF_EXP_TARGET
					t0 |= t1
					mem64[cfg + CFG_FLAGS] = t0
				end
			end

			t0 = mem64[cfg + CFG_FLAGS]
			movi @t1, CFGF_EXP_OPT
			t0 &= t1
			if t0 == 0 then
				a1 = mem64[state + sapphire.ST_PROJ_OPT]
				if a1 ~= 0 then
					a0 = OPT_OPT
					a2 = cfg
					invoke apply_extra_val_opt
					if r0 ~= PARSE_OK then
						r0 = 1
						goto .atd_ret
					end
				end
			end

			// Never inherit [project] prune into check / advise / fix / prove unless explicitly passed on CLI;
			// otherwise default prune = true for `build` only.
			movi @t1, VERB_CHECK | VERB_ADVISE | VERB_FIX | VERB_PROVE
			t0 = verb
			t0 &= t1
			if t0 == 0 then
				t0 = mem64[cfg + CFG_FLAGS]
				movi @t1, CFGF_EXP_PRUNE
				t0 &= t1
				if t0 == 0 then
					t1 = mem64[state + sapphire.ST_PROJ_PRUNE]
					if t1 ~= 0 then
						t1 -= 1
						mem64[state + sapphire.ST_GC_ENABLED] = t1
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_EXP_PRUNE
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
					elseif verb == VERB_BUILD then
						t1 = 2
						mem64[state + sapphire.ST_GC_ENABLED] = t1
					end
				end
			end

			t0 = mem64[cfg + CFG_FLAGS]
			movi @t1, CFGF_EXP_GPU
			t0 &= t1
			if t0 == 0 then
				a1 = mem64[state + sapphire.ST_PROJ_GPU]
				if a1 ~= 0 then
					a0 = OPT_GPU
					a2 = cfg
					invoke apply_asm_val_opt
					if r0 ~= PARSE_OK then
						r0 = 1
						goto .atd_ret
					end
				end
			end

			a0 = mem64[state + sapphire.ST_PROJ_INCLUDE]
			if a0 ~= 0 then
				invoke toml.apply_include_csv
			end

			// 3. Inherit [check] defaults for check / advise / fix
			movi @t1, VERB_CHECK | VERB_ADVISE | VERB_FIX
			t0 = verb
			t0 &= t1
			if t0 ~= 0 then
				t0 = mem64[cfg + CFG_FLAGS]
				movi @t1, CFGF_EXP_PROFILE
				t0 &= t1
				if t0 == 0 then
					a0 = mem64[state + sapphire.ST_CHK_PROFILE]
					if a0 ~= 0 then
						invoke apply_profile
						if a0 == toml.CHK_PROF_VERIFIED then
							t0 = mem64[cfg + CFG_FLAGS]
							movi @t1, CFGF_PROVE
							t0 |= t1
							mem64[cfg + CFG_FLAGS] = t0
							t0 = mem64[cfg + CFG_PROVE_FLAGS]
							t0 |= sapphire.PROVEF_PROFILE_VERIFIED | sapphire.PROVEF_TRANS_VAL
							mem64[cfg + CFG_PROVE_FLAGS] = t0
						end
					end
				end

				t0 = mem64[state + sapphire.ST_CHK_FLAGS_SET]
				if t0 ~= 0 then
					t1 = mem64[state + sapphire.ST_CHK_FLAGS_VAL]
					// failures_only
					a0 = t0
					a0 &= toml.CHKF_FAILURES_ONLY
					if a0 ~= 0 then
						a0 = t1
						a0 &= toml.CHKF_FAILURES_ONLY
						a1 = mem64[state + sapphire.ST_ADV_FLAGS]
						movi @a2, sapphire.ADVF_FAILURES_ONLY
						if a0 ~= 0 then
							a1 |= a2
						else
							a2 = ~a2
							a1 &= a2
						end
						mem64[state + sapphire.ST_ADV_FLAGS] = a1
					end
					// lint
					a0 = t0
					a0 &= toml.CHKF_LINT
					if a0 ~= 0 then
						a0 = t1
						a0 &= toml.CHKF_LINT
						a1 = mem64[state + sapphire.ST_ADV_FLAGS]
						if a0 ~= 0 then
							a2 = a1
							a2 &= sapphire.ADVF_NO_LINT
							if a2 == 0 then
								a1 |= sapphire.ADVF_LINT
								mem64[state + sapphire.ST_ADV_FLAGS] = a1
							end
						else
							movi @a2, ~sapphire.ADVF_LINT
							a1 &= a2
							mem64[state + sapphire.ST_ADV_FLAGS] = a1
						end
					end
					// fmt
					a0 = t0
					a0 &= toml.CHKF_FMT
					if a0 ~= 0 then
						a0 = t1
						a0 &= toml.CHKF_FMT
						a1 = mem64[state + sapphire.ST_ADV_FLAGS]
						if a0 ~= 0 then
							a2 = a1
							a2 &= sapphire.ADVF_NO_FMT
							if a2 == 0 then
								a1 |= sapphire.ADVF_FMT
								mem64[state + sapphire.ST_ADV_FLAGS] = a1
							end
						else
							movi @a2, ~sapphire.ADVF_FMT
							a1 &= a2
							mem64[state + sapphire.ST_ADV_FLAGS] = a1
						end
					end
					// pin_safe
					a0 = t0
					a0 &= toml.CHKF_PIN_SAFE
					if a0 ~= 0 then
						a0 = t1
						a0 &= toml.CHKF_PIN_SAFE
						a1 = mem64[state + sapphire.ST_ADV_FLAGS]
						if a0 ~= 0 then
							a1 |= sapphire.ADVF_PIN_SAFE
						else
							movi @a2, ~sapphire.ADVF_PIN_SAFE
							a1 &= a2
						end
						mem64[state + sapphire.ST_ADV_FLAGS] = a1
					end
				end

				t0 = mem64[state + sapphire.ST_CONTRACT_STEPS]
				if t0 == 0 then
					t1 = mem64[state + sapphire.ST_CHK_MAX_STEPS]
					if t1 ~= 0 then
						mem64[state + sapphire.ST_CONTRACT_STEPS] = t1
					end
				end
			end

			// 3b. Default hosted project entries to host ABI and compute `build/<abi>/<name>`.
			if verb == VERB_BUILD then
				t0 = mem64[cfg + CFG_FLAGS]
				movi @t1, CFGF_EXP_TARGET
				t0 &= t1
				if t0 == 0 then
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == 0 then
						t0 = mem64[stack + frame.from_conv]
						if bin ~= 0 then
							t0 = 1
						elseif t0 == 0 then
							a0 = mem64[cfg + CFG_IN]
							if a0 ~= 0 then
								invoke hydro_paths.ends_with_hydro
								t0 = r0
							end
						end
						if t0 ~= 0 then
							addr.near @a0, str_host_abi
							invoke parse_target
						end
					end
				end
				t0 = mem64[cfg + CFG_OUT]
				if t0 == 0 then
					out_p = 0
					if bin ~= 0 then
						out_p = mem64[bin + toml.BT_NAME]
					else
						t0 = mem64[stack + frame.from_conv]
						if t0 == 0 then
							a0 = mem64[cfg + CFG_IN]
							if a0 ~= 0 then
								invoke hydro_paths.ends_with_hydro
								t0 = r0
							end
						end
						if t0 ~= 0 then
							out_p = mem64[state + sapphire.ST_PROJ_NAME]
							if out_p == 0 then
								addr.near @out_p, str_conv_main
							end
						end
					end
					if out_p ~= 0 then
						t0 = mem64[state + sapphire.ST_ABI_NAME]
						if t0 == 0 then
							t1 = mem64[cfg + CFG_FLAGS]
							movi @a0, CFGF_EXP_TARGET
							t1 &= a0
							if t1 ~= 0 then
								t1 = mem64[state + sapphire.ST_ARCH]
								if t1 == sapphire.ARCH_AARCH64 then
									addr.near @t0, str_tgt_aarch64
								else
									addr.near @t0, str_tgt_x86
								end
							else
								addr.near @t0, str_host_abi
							end
						end
						slen = t0
						a0 = slen
						invoke sys.strlen
						bin = r0
						a0 = out_p
						invoke sys.strlen
						a0 := r0
						a0 += bin
						a0 += 16
						invoke sys.alloc
						mem64[cfg + CFG_OUT] = r0
						a0 := r0
						a1 = 0
						a2 = -1
						addr.near @a3, str_build_pfx
						invoke sys.buf_append_cstr
						a1 := r0
						a0 = mem64[cfg + CFG_OUT]
						a2 = -1
						a3 = slen
						invoke sys.buf_append_cstr
						a1 := r0
						a0 = mem64[cfg + CFG_OUT]
						a2 = -1
						addr.near @a3, str_slash_sep
						invoke sys.buf_append_cstr
						a1 := r0
						a0 = mem64[cfg + CFG_OUT]
						a2 = -1
						a3 = out_p
						invoke sys.buf_append_cstr
					end
				end
			end

			// 4. --debug auto-sidecar: set ST_DEFOGGER_PATH = "<out>.defogger" when not explicitly set
			if verb == VERB_BUILD then
				t0 = mem64[cfg + CFG_FLAGS]
				movi @t1, CFGF_DEBUG
				t0 &= t1
				if t0 ~= 0 then
					t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
					if t0 == 0 then
						out_p = mem64[cfg + CFG_OUT]
						if out_p == 0 then
							t0 = mem64[state + sapphire.ST_OUT_FMT]
							if t0 == sapphire.FMT_OBJECT then
								addr.near @out_p, str_def_obj
							elseif t0 == sapphire.FMT_EXE then
								addr.near @out_p, str_def_exe
							else
								addr.near @out_p, str_def_bin
							end
						end
						a0 = out_p
						invoke sys.strlen
						slen = r0
						a0 = slen
						a0 += 10
						invoke sys.alloc
						a1 := r0
						t0 = 0
						while t0 <u slen do
							t1:32 = mem8[out_p + t0]
							mem8[a1 + t0] = t1:32
							t0 += 1
						end
						addr.near @a2, str_dot_defogger
						t0 = 0
						while t0 <u 10 do
							t1:32 = mem8[a2 + t0]
							mem8[a1 + slen] = t1:32
							slen += 1
							t0 += 1
						end
						mem64[state + sapphire.ST_DEFOGGER_PATH] = a1
					end
				end
			end

			r0 = 0
			.atd_ret:
		end
		ret
	end

align 4
// parse_verb(arg0=str) -> ret0=VERB_* (VERB_NONE if unknown)
parse_verb:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let s_in @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_in = a0
			addr.near @tbl, verb_tbl
			repeat
				a1 = mem64[tbl]
				if a1 == 0 then
					res = VERB_NONE
					break
				end
				addr.near @a2, verb_tbl
				a1 += a2
				a0 = s_in
				invoke sys.streq
				if res ~= 0 then
					res = mem64[tbl + 8]
					break
				end
				tbl += 16
			until tbl == 0
		end
		ret
	end

align 4
// match_long_opt(arg0=arg, arg1=name) -> ret0=0 (no match), 1 (exact), 2 ('=' match, ret1=val_ptr)
match_long_opt:
	do
		let arg @ abi.arg0, name @ abi.arg1
		let p_arg @ abi.arg3, p_name @ abi.arg4, idx @ abi.arg5
		let ca @ abi.t0, cn @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		p_arg = arg
		p_name = name
		idx = 0
		r0 = 0
		r1 = 0
		repeat
			cn:32 = mem8[p_name + idx]
			if cn:32 == 0 then
				break
			end
			ca:32 = mem8[p_arg + idx]
			if ca:32 ~= cn:32 then
				ret
			end
			idx += 1
		until cn:32 == 0
		ca:32 = mem8[p_arg + idx]
		if ca:32 == 0 then
			r0 = 1
			ret
		end
		if ca:32 == '=' then
			r0 = 2
			r1 = p_arg
			r1 += idx
			r1 += 1
		end
		ret
	end

align 4
// is_valid_target(arg0=str) -> ret0=1 (valid) | 0 (invalid), without mutating state
is_valid_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let s_in @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_in = a0
			if s_in == 0 then
				res = 0
				goto .ivt_done
			end
			addr.near @a1, str_tgt_x86
			invoke sys.streq
			if res ~= 0 then
				res = 1
				goto .ivt_done
			end
			a0 = s_in
			addr.near @a1, str_tgt_aarch64
			invoke sys.streq
			if res ~= 0 then
				res = 1
				goto .ivt_done
			end
			a0 = s_in
			invoke sapphire.lookup_abi_tag
			if res >u sapphire.ABI_COUNT then
				res = 0
			end
			if res == 0 then
				goto .ivt_done
			end
			a0 := res
			invoke sapphire.abi_profile
			a1 = mem64[res + sapphire.AP_NAME]
			a1 += res
			a0 = s_in
			invoke sys.streq
			if res ~= 0 then
				res = 1
			end
			.ivt_done:
		end
		ret
	end

align 4
// parse_target(arg0=str) -> ret0=canonical_name_cstr (non-zero) or 0 (invalid)
parse_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, t0 @ abi.t0
		let s_in @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_in = a0
			addr.near @tbl, str_tgt_x86
			a1 = tbl
			invoke sys.streq
			if res ~= 0 then
				t0 = sapphire.ARCH_X86
				goto .raw
			end
			addr.near @tbl, str_tgt_aarch64
			a0 = s_in
			a1 = tbl
			invoke sys.streq
			if res ~= 0 then
				t0 = sapphire.ARCH_AARCH64
				.raw:
				mem64[state + sapphire.ST_ARCH] = t0
				t0 = 0
				mem64[state + sapphire.ST_ABI] = t0
				mem64[state + sapphire.ST_ABI_NAME] = t0
				res = tbl
				goto .done
			end
			a0 = s_in
			invoke sapphire.lookup_abi_tag
			if res >u sapphire.ABI_COUNT then
				res = 0
			end
			if res == 0 then
				goto .done
			end
			tbl = res
			a0 := res
			invoke sapphire.abi_profile
			a1 = mem64[res + sapphire.AP_NAME]
			a1 += res
			a0 = s_in
			invoke sys.streq
			if res == 0 then
				goto .done
			end
			a0 = tbl
			invoke sapphire.abi_profile
			t0 = mem64[res + sapphire.AP_ARCH]
			mem64[state + sapphire.ST_ARCH] = t0
			mem64[state + sapphire.ST_ABI] = tbl
			t0 = mem64[res + sapphire.AP_NAME]
			res += t0
			mem64[state + sapphire.ST_ABI_NAME] = res
			.done:
		end
		ret
	end

align 4
// parse_target_list(arg0=str, arg1=cfg) -> ret0=1 (ok) / 0 (invalid)
parse_target_list:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, cfg @ abi.s1, cnt @ abi.s2, seg_len @ abi.s3, chr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tok: u8[32]), align 16
			p = a0
			cfg = a1
			cnt = 0
			.ptl_next:
			seg_len = 0
			addr_stack @a0, frame.tok
			repeat
				chr = mem8[p]
				if chr == 0 then
					break
				end
				if chr == ',' then
					break
				end
				if seg_len >=s 31 then
					r0 = 0
					goto .ptl_ret
				end
				mem8[a0 + seg_len] = chr
				seg_len += 1
				p += 1
			until chr == 0
			if seg_len == 0 then
				r0 = 0
				goto .ptl_ret
			end
			if cnt >=s TARGET_COUNT then
				r0 = 0
				goto .ptl_ret
			end
			t0 = 0
			mem8[a0 + seg_len] = t0
			invoke parse_target
			if r0 == 0 then
				goto .ptl_ret
			end
			// Reject duplicate canonical targets
			t0 = 0
			while t0 <s cnt do
				t1 = t0
				t1 <<= 3
				t1 += CFG_TARGETS
				t1 = mem64[cfg + t1]
				if t1 == r0 then
					r0 = 0
					goto .ptl_ret
				end
				t0 += 1
			end
			t1 = cnt
			t1 <<= 3
			t1 += CFG_TARGETS
			mem64[cfg + t1] = r0
			cnt += 1
			if chr == ',' then
				p += 1
				goto .ptl_next
			end
			mem64[cfg + CFG_NTARGETS] = cnt
			// Leave active state configured to targets[0]
			a0 = mem64[cfg + CFG_TARGETS]
			invoke parse_target
			r0 = 1
			.ptl_ret:
		end
		ret
	end

align 4
// parse_gpu(arg0=str) -> ret0=1 (ok) / 0 (invalid)
parse_gpu:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, t0 @ abi.t0
		let s_in @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_in = a0
			addr.near @tbl, gpu_tbl
			repeat
				a1 = mem64[tbl]
				if a1 == 0 then
					res = 0
					break
				end
				addr.near @a2, gpu_tbl
				a1 += a2
				a0 = s_in
				invoke sys.streq
				if res ~= 0 then
					t0 = mem64[tbl + 8]
					mem64[state + sapphire.ST_GPU] = t0
					addr.near @a2, gpu_tbl
					t0 = mem64[tbl]
					t0 += a2
					mem64[state + sapphire.ST_GPU_NAME] = t0
					res = 1
					break
				end
				tbl += 16
			until tbl == 0
		end
		ret
	end

align 4
// add_adv_hide(arg0=rule_cstr)
add_adv_hide:
	do
		let a0 @ abi.arg0, arr @ abi.arg1, cnt @ abi.arg2, r0 @ abi.ret0
		let rule @ abi.s0
		frame save abi.lr, abi.s0, align 16
			rule = a0
			arr = mem64[state + sapphire.ST_ADV_HIDES]
			if arr == 0 then
				a0 = 64 * 8
				invoke sys.alloc
				arr = r0
				mem64[state + sapphire.ST_ADV_HIDES] = arr
			end
			cnt = mem64[state + sapphire.ST_ADV_HIDE_LEN]
			if cnt <s 64 then
				mem64[arr + cnt * 8] = rule
				cnt += 1
				mem64[state + sapphire.ST_ADV_HIDE_LEN] = cnt
			end
		end
		ret
	end

align 4
// add_only_syms(arg0=csv_cstr) -> ret0=1 (ok) / 0 (empty segment)
add_only_syms:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, seg @ abi.s1, slen @ abi.s2, arr @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p = a0
			if p == 0 then
				r0 = 0
				goto .aos_ret
			end
			t0:32 = mem8[p]
			if t0:32 == 0 then
				r0 = 0
				goto .aos_ret
			end
			.aos_seg:
			seg = p
			slen = 0
			.aos_scan:
			t0:32 = mem8[p]
			if t0:32 == 0 then
				goto .aos_have
			end
			if t0:32 == ',' then
				goto .aos_have
			end
			p += 1
			slen += 1
			goto .aos_scan
			.aos_have:
			if slen == 0 then
				r0 = 0
				goto .aos_ret
			end
			// Copy segment into arena NUL-terminated cstr
			a0 = slen
			a0 += 1
			invoke sys.alloc
			a1 = r0
			t0 = 0
			while t0 <u slen do
				t1:32 = mem8[seg + t0]
				mem8[a1 + t0] = t1:32
				t0 += 1
			end
			t1 = 0
			mem8[a1 + slen] = t1:32
			seg = a1
			// Ensure capacity in ST_ONLY_SYMS (doubling, no cap)
			cnt = mem64[state + sapphire.ST_ONLY_LEN]
			t0 = mem64[state + sapphire.ST_ONLY_CAP]
			if cnt >=u t0 then
				if t0 == 0 then
					t0 = 16
				else
					t0 <<= 1
				end
				a0 = t0
				a0 <<= 3
				mem64[state + sapphire.ST_ONLY_CAP] = t0
				invoke sys.alloc
				arr = r0
				a1 = mem64[state + sapphire.ST_ONLY_SYMS]
				t0 = 0
				while t0 <u cnt do
					t1 = mem64[a1 + t0 * 8]
					mem64[arr + t0 * 8] = t1
					t0 += 1
				end
				mem64[state + sapphire.ST_ONLY_SYMS] = arr
			else
				arr = mem64[state + sapphire.ST_ONLY_SYMS]
			end
			mem64[arr + cnt * 8] = seg
			cnt += 1
			mem64[state + sapphire.ST_ONLY_LEN] = cnt
			t0:32 = mem8[p]
			if t0:32 == ',' then
				p += 1
				goto .aos_seg
			end
			r0 = 1
			.aos_ret:
		end
		ret
	end

align 4
// add_cli_pin(arg0=pin_name_cstr) -> ret0=1 (ok) / 0 (invalid)
add_cli_pin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let val @ abi.s0, arr @ abi.s1, cnt @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			val = a0
			if val == 0 then
				r0 = 0
				goto .acp_ret
			end
			t0:32 = mem8[val]
			if t0:32 == 0 then
				r0 = 0
				goto .acp_ret
			end
			cnt = mem64[state + sapphire.ST_CLI_PIN_LEN]
			t0 = mem64[state + sapphire.ST_CLI_PIN_CAP]
			if cnt >=u t0 then
				if t0 == 0 then
					t0 = 8
				else
					t0 <<= 1
				end
				a0 = t0
				a0 <<= 3
				mem64[state + sapphire.ST_CLI_PIN_CAP] = t0
				invoke sys.alloc
				arr = r0
				a1 = mem64[state + sapphire.ST_CLI_PINS]
				t0 = 0
				while t0 <u cnt do
					t1 = mem64[a1 + t0 * 8]
					mem64[arr + t0 * 8] = t1
					t0 += 1
				end
				mem64[state + sapphire.ST_CLI_PINS] = arr
			else
				arr = mem64[state + sapphire.ST_CLI_PINS]
			end
			mem64[arr + cnt * 8] = val
			cnt += 1
			mem64[state + sapphire.ST_CLI_PIN_LEN] = cnt
			r0 = 1
			.acp_ret:
		end
		ret
	end

align 4
// push_pos_arg(arg0=CliCfg*, arg1=cstr) — appends positional argument to dynamically grown cfg.pos_args
push_pos_arg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, val @ abi.s1, arr @ abi.s2, cnt @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cfg = a0
			val = a1
			cnt = mem64[cfg + CFG_POS_LEN]
			t0 = mem64[cfg + CFG_POS_CAP]
			if cnt >=u t0 then
				if t0 == 0 then
					t0 = 8
				else
					t0 <<= 1
				end
				a0 = t0
				a0 <<= 3
				mem64[cfg + CFG_POS_CAP] = t0
				invoke sys.alloc
				arr = r0
				a1 = mem64[cfg + CFG_POS_ARGS]
				t0 = 0
				while t0 <u cnt do
					t1 = mem64[a1 + t0 * 8]
					mem64[arr + t0 * 8] = t1
					t0 += 1
				end
				mem64[cfg + CFG_POS_ARGS] = arr
			else
				arr = mem64[cfg + CFG_POS_ARGS]
			end
			mem64[arr + cnt * 8] = val
			cnt += 1
			mem64[cfg + CFG_POS_LEN] = cnt
			if cnt == 1 then
				mem64[cfg + CFG_IN] = val
			end
		end
		ret
	end

align 4
// lookup_opt(arg0=arg, arg1=verb_bit) -> ret0=opt_id (0=unknown, -1=bool with '='), ret1=inline_val_or_0
lookup_opt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let arg @ abi.s0, vbit @ abi.s1, tbl @ abi.s2, sch @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			arg = a0
			vbit = a1
			addr.near @tbl, opt_tbl
			r0 = 0
			r1 = 0
			t0:32 = mem8[arg + 1]
			if t0:32 == '-' then
				// Long option: --name or --name=val
				t0 = mem64[tbl]
				while t0 ~= 0 do
					t1 = mem64[tbl + 32]
					t1 &= vbit
					if t1 ~= 0 then
						a0 = arg
						a1 = mem64[tbl + 16]
						addr.near @t1, opt_tbl
						a1 += t1
						invoke match_long_opt
						if r0 == 1 then
							r0 = mem64[tbl]
							r1 = 0
							break
						end
						if r0 == 2 then
							t0 = mem64[tbl + 24]
							t0 &= OF_VAL
							if t0 == 0 then
								r0 = -1
								r1 = 0
							else
								r0 = mem64[tbl]
							end
							break
						end
					end
					tbl += 40
					t0 = mem64[tbl]
				end
			else
				// Short option: -X (or -Xval if OF_GLUED)
				sch = t0
				if sch ~= 0 then
					t0 = mem64[tbl]
					while t0 ~= 0 do
						t1 = mem64[tbl + 32]
						t1 &= vbit
						if t1 ~= 0 then
							t1 = mem64[tbl + 8]
							if t1 == sch then
								t0:32 = mem8[arg + 2]
								if t0:32 == 0 then
									r0 = mem64[tbl]
									r1 = 0
								else
									t1 = mem64[tbl + 24]
									t1 &= OF_GLUED
									if t1 ~= 0 then
										r0 = mem64[tbl]
										r1 = arg
										r1 += 2
									end
								end
								break
							end
						end
						tbl += 40
						t0 = mem64[tbl]
					end
				end
			end
		end
		ret
	end

align 4
// apply_asm_val_opt(arg0=opt_id, arg1=val, arg2=cfg) -> ret0=PARSE_OK|PARSE_ERR
// Handles OPT_TARGET..OPT_OUTPUT (7..13)
apply_asm_val_opt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let oid @ abi.s0, val @ abi.s1, cfg @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			oid = a0
			val = a1
			cfg = a2
			match oid
				when OPT_TARGET then
					t0 = mem64[cfg + CFG_VERB]
					movi @a1, VERB_CHECK | VERB_TEST | VERB_QUERY | VERB_SCAFFOLD | VERB_FIX | VERB_FMT | VERB_SERVE | VERB_PROJECT | VERB_PROVE
					t0 &= a1
					if t0 ~= 0 then
						a0 = val
						a1 = cfg
						invoke parse_target_list
					else
						a0 = val
						invoke parse_target
					end
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_target
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						t0 = mem64[cfg + CFG_FLAGS]
						movi @a1, CFGF_EXP_TARGET
						t0 |= a1
						mem64[cfg + CFG_FLAGS] = t0
						r0 = PARSE_OK
					end
				when OPT_GPU then
					a0 = val
					invoke parse_gpu
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_gpu
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						t0 = mem64[cfg + CFG_FLAGS]
						movi @a1, CFGF_EXP_GPU
						t0 |= a1
						mem64[cfg + CFG_FLAGS] = t0
						r0 = PARSE_OK
					end
				when OPT_EMIT then
					a0 = val
					addr.near @a1, str_emit_bin
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 0
						mem64[state + sapphire.ST_OUT_FMT] = t0
						t0 = mem64[cfg + CFG_FLAGS]
						movi @a1, CFGF_EXP_EMIT
						t0 |= a1
						mem64[cfg + CFG_FLAGS] = t0
						r0 = PARSE_OK
					else
						a0 = val
						addr.near @a1, str_emit_obj
						invoke sys.streq
						if r0 ~= 0 then
							t0 = sapphire.FMT_OBJECT
							mem64[state + sapphire.ST_OUT_FMT] = t0
							t0 = mem64[cfg + CFG_FLAGS]
							movi @a1, CFGF_EXP_EMIT
							t0 |= a1
							mem64[cfg + CFG_FLAGS] = t0
							r0 = PARSE_OK
						else
							a0 = val
							addr.near @a1, str_emit_exe
							invoke sys.streq
							if r0 ~= 0 then
								t0 = sapphire.FMT_EXE
								mem64[state + sapphire.ST_OUT_FMT] = t0
								t0 = 0
								mem64[state + sapphire.ST_EXE_IS_LIB] = t0
								t0 = mem64[cfg + CFG_FLAGS]
								movi @a1, CFGF_EXP_EMIT
								t0 |= a1
								mem64[cfg + CFG_FLAGS] = t0
								r0 = PARSE_OK
							else
								a0 = val
								addr.near @a1, str_emit_exe_lib
								invoke sys.streq
								if r0 ~= 0 then
									t0 = sapphire.FMT_EXE
									mem64[state + sapphire.ST_OUT_FMT] = t0
									t0 = 1
									mem64[state + sapphire.ST_EXE_IS_LIB] = t0
									t0 = mem64[cfg + CFG_FLAGS]
									movi @a1, CFGF_EXP_EMIT
									t0 |= a1
									mem64[cfg + CFG_FLAGS] = t0
									r0 = PARSE_OK
								else
									a0 = 2
									addr.near @a1, msg_bad_emit
									invoke sys.write_cstr
									r0 = PARSE_ERR
								end
							end
						end
					end
				when OPT_STD then
					mem64[state + sapphire.ST_STD_DIR] = val
					r0 = PARSE_OK
				when OPT_INCLUDE then
					a0 = val
					invoke core_decl.add_inc_dir
					r0 = PARSE_OK
				when OPT_DEFINE then
					a0 = val
					invoke core_decl.add_cli_define
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						r0 = PARSE_OK
					end
				else
					// OPT_OUTPUT
					mem64[cfg + CFG_OUT] = val
					r0 = PARSE_OK
			end
		end
		ret
	end

align 4
// _parse_opt_pass_bit(arg0=cstr) -> ret0=OPTSKIP_* bit or 0
_parse_opt_pass_bit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s = a0
			addr.near @a1, str_op_rewrite
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_MACHINE_REWRITE
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_inline
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_INLINE
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_peephole
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_PEEPHOLE
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_branch_inv
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_BRANCH_INV
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_jump_thread
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_JUMP_THREAD
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_lowreg
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_LOWREG
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_loop_rot
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_LOOP_ROT
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_loop_align
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_LOOP_ALIGN
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_cmov
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_CMOV
				goto .ret
			end
			a0 = s
			addr.near @a1, str_op_cfg_fold
			invoke sys.streq
			if r0 ~= 0 then
				r0 = sapphire.OPTSKIP_CFG_FOLD
				goto .ret
			end
			r0 = 0
			.ret:
		end
		ret
	end

align 4
// apply_extra_val_opt(arg0=opt_id, arg1=val, arg2=cfg) -> ret0=PARSE_OK|PARSE_ERR
// Handles OPT_DEFOGGER..OPT_ORG (14..22)
apply_extra_val_opt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let oid @ abi.s0, val @ abi.s1, cfg @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			oid = a0
			val = a1
			cfg = a2
			match oid
				when OPT_DEFOGGER then
					mem64[state + sapphire.ST_DEFOGGER_PATH] = val
					r0 = PARSE_OK
				when OPT_MAP then
					mem64[state + sapphire.ST_MAP_PATH] = val
					r0 = PARSE_OK
				when OPT_LIST then
					mem64[state + sapphire.ST_LIST_PATH] = val
					r0 = PARSE_OK
				when OPT_DEPS then
					mem64[state + sapphire.ST_DEP_PATH] = val
					r0 = PARSE_OK
				when OPT_REMAP then
					a0 = val
					invoke debug_info.add_path_prefix_map
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						r0 = PARSE_OK
					end
				when OPT_HIDE then
					a0 = val
					invoke add_adv_hide
					r0 = PARSE_OK
				when OPT_FORMAT then
					a0 = val
					addr.near @a1, str_fmt_listing
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 0
						mem64[state + sapphire.ST_DIS_SRC] = t0
						r0 = PARSE_OK
					else
						a0 = val
						addr.near @a1, str_fmt_asm
						invoke sys.streq
						if r0 ~= 0 then
							t0 = 1
							mem64[state + sapphire.ST_DIS_SRC] = t0
							r0 = PARSE_OK
						else
							a0 = 2
							addr.near @a1, msg_bad_format
							invoke sys.write_cstr
							r0 = PARSE_ERR
						end
					end
				when OPT_BITS then
					a0 = val
					invoke sys.parse_u64
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_bits
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						match r0
							when 16, 32, 64 then
								mem64[state + sapphire.ST_DIS_BITS] = r0
								t0 = 1
								mem64[cfg + CFG_BITS_EXP] = t0
								r0 = PARSE_OK
							else
								a0 = 2
								addr.near @a1, msg_bad_bits
								invoke sys.write_cstr
								r0 = PARSE_ERR
						end
					end
				when OPT_ORG then
					a0 = val
					invoke sys.parse_u64
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						mem64[state + sapphire.ST_ORG] = r0
						r0 = PARSE_OK
					end
				when OPT_KEY, OPT_PUBKEY, OPT_FILTER, OPT_PREFIX then
					mem64[cfg + CFG_KEY] = val
					r0 = PARSE_OK
				when OPT_TRUST, OPT_REQ_TRUST, OPT_QEMU, OPT_SEARCH then
					mem64[cfg + CFG_TRUST] = val
					r0 = PARSE_OK
				when OPT_SOURCE_ROOT then
					mem64[cfg + CFG_SOURCE_ROOT] = val
					r0 = PARSE_OK
				when OPT_OUT_DIR then
					mem64[cfg + CFG_OUT_DIR] = val
					r0 = PARSE_OK
				when OPT_CONTRACT_STEPS then
					a0 = val
					invoke sys.parse_u64
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					elseif r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						mem64[state + sapphire.ST_CONTRACT_STEPS] = r0
						r0 = PARSE_OK
					end
				when OPT_ONLY then
					a0 = val
					invoke add_only_syms
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						r0 = PARSE_OK
					end
				when OPT_PIN then
					a0 = val
					invoke add_cli_pin
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						r0 = PARSE_OK
					end
				when OPT_BASE_DIR then
					mem64[state + sapphire.ST_BASE_DIR] = val
					r0 = PARSE_OK
				when OPT_IN then
					mem64[cfg + CFG_OPT_IN] = val
					r0 = PARSE_OK
				when OPT_OUT then
					mem64[cfg + CFG_OPT_OUT] = val
					r0 = PARSE_OK
				when OPT_SAVE then
					mem64[cfg + CFG_OPT_SAVE] = val
					r0 = PARSE_OK
				when OPT_LOCALS then
					mem64[cfg + CFG_OPT_LOCALS] = val
					r0 = PARSE_OK
				when OPT_HYDRO then
					mem64[cfg + CFG_OPT_HYDRO] = val
					r0 = PARSE_OK
				when OPT_FIELDS then
					mem64[cfg + CFG_OPT_FIELDS] = val
					r0 = PARSE_OK
				when OPT_LAYOUT then
					mem64[cfg + CFG_OPT_LAYOUT] = val
					r0 = PARSE_OK
				when OPT_LAYER then
					mem64[cfg + CFG_OPT_LAYER] = val
					r0 = PARSE_OK
				when OPT_REGIONS then
					mem64[cfg + CFG_OPT_REGIONS] = val
					r0 = PARSE_OK
				when OPT_OPT then
					a0 = val
					addr.near @a1, str_opt_none
					invoke sys.streq
					if r0 ~= 0 then
						t0 = sapphire.OPT_LVL_NONE
						mem64[state + sapphire.ST_OPT_LEVEL] = t0
						t0 = mem64[cfg + CFG_FLAGS]
						movi @a1, CFGF_EXP_OPT
						t0 |= a1
						mem64[cfg + CFG_FLAGS] = t0
						r0 = PARSE_OK
					else
						a0 = val
						addr.near @a1, str_opt_safe
						invoke sys.streq
						if r0 ~= 0 then
							t0 = sapphire.OPT_LVL_SAFE
							mem64[state + sapphire.ST_OPT_LEVEL] = t0
							t0 = mem64[cfg + CFG_FLAGS]
							movi @a1, CFGF_EXP_OPT
							t0 |= a1
							mem64[cfg + CFG_FLAGS] = t0
							r0 = PARSE_OK
						else
							a0 = val
							addr.near @a1, str_opt_max
							invoke sys.streq
							if r0 ~= 0 then
								t0 = sapphire.OPT_LVL_MAX
								mem64[state + sapphire.ST_OPT_LEVEL] = t0
								t0 = mem64[cfg + CFG_FLAGS]
								movi @a1, CFGF_EXP_OPT
								t0 |= a1
								mem64[cfg + CFG_FLAGS] = t0
								r0 = PARSE_OK
							else
								a0 = 2
								addr.near @a1, msg_bad_opt_lvl
								invoke sys.write_cstr
								r0 = PARSE_ERR
							end
						end
					end
				when OPT_OPT_STATS then
					t0 = 1
					mem64[state + sapphire.ST_OPT_STATS_FLAGS] = t0
					r0 = PARSE_OK
				when OPT_OPT_DISABLE then
					a0 = val
					invoke _parse_opt_pass_bit
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt_pass
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						t0 = mem64[state + sapphire.ST_OPT_DISABLE_MASK]
						t0 |= r0
						mem64[state + sapphire.ST_OPT_DISABLE_MASK] = t0
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 |= sapphire.CACHEF_DISABLED
						mem64[state + sapphire.ST_CACHE_FLAGS] = t0
						r0 = PARSE_OK
					end
				when OPT_OPT_ONLY then
					a0 = val
					invoke _parse_opt_pass_bit
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt_pass
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						t0 = mem64[state + sapphire.ST_OPT_ONLY_MASK]
						t0 |= r0
						mem64[state + sapphire.ST_OPT_ONLY_MASK] = t0
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 |= sapphire.CACHEF_DISABLED
						mem64[state + sapphire.ST_CACHE_FLAGS] = t0
						r0 = PARSE_OK
					end
				when OPT_PROFILE then
					a0 = val
					addr.near @a1, str_prof_fast
					invoke sys.streq
					if r0 ~= 0 then
						a0 = toml.CHK_PROF_FAST
						invoke apply_profile
						t0 = mem64[cfg + CFG_FLAGS]
						movi @a1, CFGF_EXP_PROFILE
						t0 |= a1
						mem64[cfg + CFG_FLAGS] = t0
						r0 = PARSE_OK
					else
						a0 = val
						addr.near @a1, str_prof_strict
						invoke sys.streq
						if r0 ~= 0 then
							a0 = toml.CHK_PROF_STRICT
							invoke apply_profile
							t0 = mem64[cfg + CFG_FLAGS]
							movi @a1, CFGF_EXP_PROFILE
							t0 |= a1
							mem64[cfg + CFG_FLAGS] = t0
							r0 = PARSE_OK
						else
							a0 = val
							addr.near @a1, str_prof_stdlib
							invoke sys.streq
							if r0 ~= 0 then
								a0 = toml.CHK_PROF_STDLIB
								invoke apply_profile
								t0 = mem64[cfg + CFG_FLAGS]
								movi @a1, CFGF_EXP_PROFILE
								t0 |= a1
								mem64[cfg + CFG_FLAGS] = t0
								r0 = PARSE_OK
							else
								a0 = val
								addr.near @a1, str_prof_verified
								invoke sys.streq
								if r0 ~= 0 then
									a0 = toml.CHK_PROF_VERIFIED
									invoke apply_profile
									t0 = mem64[cfg + CFG_FLAGS]
									movi @a1, CFGF_EXP_PROFILE | CFGF_PROVE
									t0 |= a1
									mem64[cfg + CFG_FLAGS] = t0
									t0 = mem64[cfg + CFG_PROVE_FLAGS]
									t0 |= sapphire.PROVEF_PROFILE_VERIFIED | sapphire.PROVEF_TRANS_VAL
									mem64[cfg + CFG_PROVE_FLAGS] = t0
									r0 = PARSE_OK
								else
									a0 = 2
									addr.near @a1, msg_bad_profile
									invoke sys.write_cstr
									r0 = PARSE_ERR
								end
							end
						end
					end
				when OPT_OPT_EQUIV then
					a0 = val
					addr.near @a1, str_opt_safe
					invoke sys.streq
					if r0 ~= 0 then
						t0 = sapphire.OPT_LVL_SAFE
						mem64[cfg + CFG_OPT_EQUIV] = t0
						r0 = PARSE_OK
					else
						a0 = val
						addr.near @a1, str_opt_max
						invoke sys.streq
						if r0 ~= 0 then
							t0 = sapphire.OPT_LVL_MAX
							mem64[cfg + CFG_OPT_EQUIV] = t0
							r0 = PARSE_OK
						else
							a0 = 2
							addr.near @a1, msg_bad_opt_lvl
							invoke sys.write_cstr
							r0 = PARSE_ERR
						end
					end
				when OPT_BMC then
					a0 = val
					invoke sys.parse_u64
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					elseif r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						mem64[cfg + CFG_BMC_K] = r0
						r0 = PARSE_OK
					end
				when OPT_EMIT_SMT then
					mem64[cfg + CFG_EMIT_SMT] = val
					r0 = PARSE_OK
				when OPT_SOLVER then
					mem64[cfg + CFG_SOLVER] = val
					r0 = PARSE_OK
				when OPT_CROSS_CHECK then
					mem64[state + sapphire.ST_CROSS_CHECK] = val
					r0 = PARSE_OK
				when OPT_EMIT_VAPOR then
					mem64[state + sapphire.ST_EMIT_VAPOR] = val
					r0 = PARSE_OK
				when OPT_SOLVER_BUDGET then
					a0 = val
					invoke _parse_pos_u64_strict
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						mem64[state + sapphire.ST_SOLVER_BUDGET] = r0
						r0 = PARSE_OK
					end
				when OPT_TIMEOUT then
					a0 = val
					invoke sys.parse_u64
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						mem64[cfg + CFG_TIMEOUT] = r0
						r0 = PARSE_OK
					end
				when OPT_HEADER then
					mem64[cfg + CFG_OPT_HEADER] = val
					r0 = PARSE_OK
				when OPT_DEF then
					mem64[cfg + CFG_OPT_DEF] = val
					r0 = PARSE_OK
				when OPT_EMIT_ASM then
					mem64[cfg + CFG_OPT_EMIT_ASM] = val
					r0 = PARSE_OK
				when OPT_LINK_REPORT then
					mem64[state + sapphire.ST_LINK_REPORT_PATH] = val
					r0 = PARSE_OK
				when OPT_CACHE_DIR then
					mem64[state + sapphire.ST_CACHE_DIR] = val
					r0 = PARSE_OK
				when OPT_JOBS then
					a0 = val
					invoke sys.parse_u64
					if r1 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_jobs
						invoke sys.write_cstr
						r0 = PARSE_ERR
					elseif r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_jobs
						invoke sys.write_cstr
						r0 = PARSE_ERR
					else
						mem64[state + sapphire.ST_JOBS] = r0
						r0 = PARSE_OK
					end
				else
					r0 = PARSE_ERR
			end
		end
		ret
	end

align 4
// parse_verb_args(arg0=verb_bit, arg1=argc, arg2=argv, arg3=cfg) -> ret0=PARSE_OK|PARSE_HELP|PARSE_ERR
parse_verb_args:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let vbit @ abi.s0, argc @ abi.s1, argv @ abi.s2, cfg @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(after_dd: u64, cur_arg: u64, proof_symbol: u64), align 16
			vbit = a0
			argc = a1
			argv = a2
			cfg = a3

			t0 = 0
			mem64[cfg + CFG_IN] = t0
			mem64[cfg + CFG_OUT] = t0
			mem64[cfg + CFG_BITS_EXP] = t0
			mem64[cfg + CFG_FLAGS] = t0
			mem64[cfg + CFG_KEY] = t0
			mem64[cfg + CFG_TRUST] = t0
			mem64[cfg + CFG_SOURCE_ROOT] = t0
			mem64[cfg + CFG_OUT_DIR] = t0
			mem64[cfg + CFG_PROVE_FLAGS] = t0
			mem64[cfg + CFG_OPT_EQUIV] = t0
			mem64[cfg + CFG_BMC_K] = t0
			mem64[cfg + CFG_EMIT_SMT] = t0
			mem64[cfg + CFG_SOLVER] = t0
			mem64[cfg + CFG_OPT_HEADER] = t0
			mem64[cfg + CFG_OPT_DEF] = t0
			mem64[cfg + CFG_OPT_EMIT_ASM] = t0
			mem64[cfg + CFG_RUN_ARGC] = t0
			mem64[cfg + CFG_RUN_ARGV] = t0
			mem64[stack + frame.proof_symbol] = t0
			movi @t1, VERB_FMT
			if vbit == t1 then
				movi @t1, CFGF_FMT_ONLY
				mem64[cfg + CFG_FLAGS] = t1
			end
			movi @t1, 30000
			mem64[cfg + CFG_TIMEOUT] = t1
			mem64[cfg + CFG_VERB] = vbit
			mem64[stack + frame.after_dd] = t0

			match vbit
				when VERB_DISASM then
					t0 = 64
					mem64[state + sapphire.ST_DIS_BITS] = t0
					t0 = 0
					mem64[state + sapphire.ST_DIS_SRC] = t0
					mem64[state + sapphire.ST_ORG] = t0
				when VERB_CHECK then
					t0 = 1
					mem64[state + sapphire.ST_COLLECT_ADV] = t0
					t0 = sapphire.ADVF_STRICT
					mem64[state + sapphire.ST_ADV_FLAGS] = t0
				when VERB_ADVISE then
					t0 = 1
					mem64[state + sapphire.ST_COLLECT_ADV] = t0
				when VERB_EXPAND then
					t0 = 1
					mem64[state + sapphire.ST_SHOW_EXPAND] = t0
			end
			movi @t1, VB_MULTI
			t0 = vbit
			t0 &= t1
			if t0 ~= 0 then
				movi @t1, VERB_EXPORT
				if vbit ~= t1 then
					t0 = 1
					mem64[state + sapphire.ST_COLLECT_ADV] = t0
				end
			end
			movi @t1, VERB_PROVE
			if vbit == t1 then
				t0 = 1
				mem64[state + sapphire.ST_COLLECT_ADV] = t0
				t0 = sapphire.ADVF_STRICT | sapphire.ADVF_CONTRACTS
				mem64[state + sapphire.ST_ADV_FLAGS] = t0
			end

			idx = 2
			.pva_loop:
			if idx >=s argc then
				goto .pva_done
			end
			t0 = mem64[argv + idx * 8]
			mem64[stack + frame.cur_arg] = t0

			t1 = mem64[stack + frame.after_dd]
			if t1 == 0 then
				t1:32 = mem8[t0]
				if t1:32 == '-' then
					t1:32 = mem8[t0 + 1]
					if t1:32 == 0 then
						// Standalone '-' is a positional stdin input path
						goto .pva_pos
					end
					if t1:32 == '-' then
						t1:32 = mem8[t0 + 2]
						if t1:32 == 0 then
							movi @t1, VERB_RUN
							if vbit == t1 then
								idx += 1
								t0 = argc
								t0 -= idx
								mem64[cfg + CFG_RUN_ARGC] = t0
								t0 = idx
								t0 <<= 3
								t0 += argv
								mem64[cfg + CFG_RUN_ARGV] = t0
								goto .pva_done
							end
							t0 = 1
							mem64[stack + frame.after_dd] = t0
							idx += 1
							goto .pva_loop
						end
					end
					a0 = t0
					a1 = vbit
					invoke lookup_opt
					if r0 <=s 0 then
						a0 = 2
						addr.near @a1, msg_bad_opt
						invoke sys.write_cstr
						r0 = PARSE_ERR
						goto .pva_ret
					end
					if r0 == OPT_HELP then
						a0 = 1
						a1 = vbit
						invoke print_verb_help
						a0 = 0
						invoke sys.exit
					end
					if r0 == OPT_HELP_ALL then
						r0 = PARSE_HELP_ALL
						goto .pva_ret
					end
					if r0 == OPT_ALL then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_ALL
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_DEBUG then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_DEBUG
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_PROVE then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_PROVE
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_TRANS_VAL then
						t0 = mem64[cfg + CFG_PROVE_FLAGS]
						t0 |= sapphire.PROVEF_TRANS_VAL
						mem64[cfg + CFG_PROVE_FLAGS] = t0
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_PROVE
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_FMT_ONLY then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_FMT_ONLY
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_FREESTANDING then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_FREESTANDING
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_ALLOW_NON_C_ABI then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_ALLOW_NON_C_ABI
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_ALLOW_CONTRACT_VIOLATIONS then
						t0 = mem64[cfg + CFG_FLAGS]
						movi @t1, CFGF_ALLOW_CONTRACT_VIOLATIONS
						t0 |= t1
						mem64[cfg + CFG_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_CHECK_CT then
						t0 = mem64[cfg + CFG_PROVE_FLAGS]
						t0 |= sapphire.PROVEF_CHECK_CT
						mem64[cfg + CFG_PROVE_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_NO_CACHE then
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 |= sapphire.CACHEF_DISABLED
						mem64[state + sapphire.ST_CACHE_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_NO_IMAGE_CACHE then
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 |= sapphire.CACHEF_NO_IMG_CACHE
						mem64[state + sapphire.ST_CACHE_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_CACHE_REPORT then
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 |= sapphire.CACHEF_REPORT
						mem64[state + sapphire.ST_CACHE_FLAGS] = t0
						if r1 ~= 0 then
							t0:32 = mem8[r1]
							if t0:32 ~= 0 then
								mem64[state + sapphire.ST_CACHE_REPORT_PATH] = r1
							end
						else
							t0 = idx
							t0 += 1
							if t0 <s argc then
								a0 = mem64[argv + t0 * 8]
								t1:32 = mem8[a0]
								if t1:32 ~= 0 then
									if t1:32 ~= '-' then
										mem64[stack + frame.cur_arg] = a0
										invoke ends_with_asm
										if r0 == 0 then
											a0 = mem64[stack + frame.cur_arg]
											invoke hydro_paths.ends_with_hydro
											if r0 == 0 then
												t0 = mem64[stack + frame.cur_arg]
												mem64[state + sapphire.ST_CACHE_REPORT_PATH] = t0
												idx += 1
											end
										end
									end
								end
							end
						end
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_OPT_STATS then
						t0 = 1
						mem64[state + sapphire.ST_OPT_STATS_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_FORCE_ALL_PASSES then
						t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
						t0 |= sapphire.CACHEF_FORCE_ALL_PASSES
						mem64[state + sapphire.ST_CACHE_FLAGS] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 == OPT_NO_LEGACY_HYDRO_TEXT then
						t0 = sapphire.HYDRO_LOWER_DIRECT_STRICT
						mem64[state + sapphire.ST_HYDRO_LOWER_MODE] = t0
						idx += 1
						goto .pva_loop
					end
					if r0 <s OPT_FIRST_VAL then
						match r0
							when OPT_PRUNE then
								t0 = 1
								mem64[state + sapphire.ST_GC_ENABLED] = t0
								t0 = mem64[cfg + CFG_FLAGS]
								movi @t1, CFGF_NO_PRUNE
								t1 = ~t1
								t0 &= t1
								movi @t1, CFGF_EXP_PRUNE
								t0 |= t1
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_NO_PRUNE then
								t0 = 0
								mem64[state + sapphire.ST_GC_ENABLED] = t0
								t0 = mem64[cfg + CFG_FLAGS]
								movi @t1, CFGF_NO_PRUNE | CFGF_EXP_PRUNE
								t0 |= t1
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_CONTRACTS then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_CONTRACTS
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_EXPLAIN then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_EXPLAIN
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_NO_SIMD then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_NO_SIMD
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_LINT then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_LINT
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_FMT then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_FMT
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_FIX then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_FIX
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_UNSAFE then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_UNSAFE
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_DIFF then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_DIFF
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_ALL_FILES then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_ALL_FILES
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_PIN_SAFE then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_PIN_SAFE
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_NO_LINT then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_NO_LINT
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_NO_FMT then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_NO_FMT
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_TOML then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_TOML
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_WRITE then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_WRITE
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_CHK_MAN then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_CHECK
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_EMBED_SRC then
								t0 = 1
								mem64[state + sapphire.ST_EMBED_SRC] = t0
							when OPT_DRY_RUN then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_DRY_RUN
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_VERIFY_CONTRACTS then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_VERIFY_CONTRACTS
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_ALLOW_MAJOR then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_ALLOW_MAJOR
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_SIGN_MACHO then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_SIGN_MACHO
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_CHECK_UNEMITTED then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								movi @t1, sapphire.ADVF_CHECK_UNEMITTED
								t0 |= t1
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_FUZZ_COV then
								t0 = 1
								mem64[state + sapphire.ST_FUZZ_COV] = t0
							when OPT_KEEP_TMP then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_KEEP_TMP
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_FAILURES_ONLY then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								movi @t1, sapphire.ADVF_FAILURES_ONLY
								t0 |= t1
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_JSON then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_JSON
								mem64[cfg + CFG_FLAGS] = t0
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								movi @t1, sapphire.ADVF_JSON
								t0 |= t1
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_MCP then
								t0 = mem64[cfg + CFG_FLAGS]
								t0 |= CFGF_MCP
								mem64[cfg + CFG_FLAGS] = t0
							when OPT_STD_PIN then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								movi @t1, sapphire.ADVF_STD_PIN
								t0 |= t1
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_FIX_CONTRACTS then
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								movi @t1, sapphire.ADVF_FIX_CONTRACTS
								t0 |= t1
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
							when OPT_EQUIV then
								t0 = mem64[cfg + CFG_PROVE_FLAGS]
								t0 |= sapphire.PROVEF_EQUIV
								mem64[cfg + CFG_PROVE_FLAGS] = t0
							when OPT_CHECK_MEM then
								t0 = mem64[cfg + CFG_PROVE_FLAGS]
								t0 |= sapphire.PROVEF_CHECK_MEM
								mem64[cfg + CFG_PROVE_FLAGS] = t0
							when OPT_CHECK_ARITH then
								t0 = mem64[cfg + CFG_PROVE_FLAGS]
								t0 |= sapphire.PROVEF_CHECK_ARITH
								mem64[cfg + CFG_PROVE_FLAGS] = t0
							when OPT_DLLEXPORT then
								t0 = 1
								mem64[state + sapphire.ST_DLLEXPORT] = t0
							else
								t0 = mem64[state + sapphire.ST_ADV_FLAGS]
								t0 |= sapphire.ADVF_INTENT
								mem64[state + sapphire.ST_ADV_FLAGS] = t0
						end
						idx += 1
						goto .pva_loop
					end
					// Value option
					a0 := r0
					a1 := r1
					if a1 == 0 then
						idx += 1
						if idx >=s argc then
							a0 = 2
							addr.near @a1, msg_bad_opt
							invoke sys.write_cstr
							r0 = PARSE_ERR
							goto .pva_ret
						end
						a1 = mem64[argv + idx * 8]
					end
					a2 = cfg
					if a0 <=s OPT_OUTPUT then
						invoke apply_asm_val_opt
					else
						invoke apply_extra_val_opt
					end
					if r0 ~= PARSE_OK then
						goto .pva_ret
					end
					idx += 1
					goto .pva_loop
				end
			end

			.pva_pos:
			// Positional input argument (disallowed for 0-input verbs)
			if vbit == VERB_VERSION then
				a0 = 2
				addr.near @a1, msg_extra_pos
				invoke sys.write_cstr
				r0 = PARSE_ERR
				goto .pva_ret
			end
			if vbit == VERB_STD_MANIFEST then
				a0 = 2
				addr.near @a1, msg_extra_pos
				invoke sys.write_cstr
				r0 = PARSE_ERR
				goto .pva_ret
			end
			movi @t1, VB_MULTI
			t0 = vbit
			t0 &= t1
			if t0 ~= 0 then
				a0 = cfg
				a1 = mem64[stack + frame.cur_arg]
				invoke push_pos_arg
				idx += 1
				goto .pva_loop
			end
			t1 = mem64[cfg + CFG_IN]
			if t1 ~= 0 then
				movi @t0, VERB_PROVE
				if vbit == t0 then
					t0 = mem64[stack + frame.proof_symbol]
					if t0 == 0 then
						t0 = mem64[stack + frame.cur_arg]
						mem64[stack + frame.proof_symbol] = t0
						idx += 1
						goto .pva_loop
					end
				end
				.pva_extra:
				a0 = 2
				addr.near @a1, msg_extra_pos
				invoke sys.write_cstr
				r0 = PARSE_ERR
				goto .pva_ret
			end
			t0 = mem64[stack + frame.cur_arg]
			mem64[cfg + CFG_IN] = t0
			idx += 1
			goto .pva_loop

			.pva_done:
			movi @t1, VERB_PROVE
			if vbit == t1 then
				// Defer narrowing until all --only flags and positionals are known.
				a1 = mem64[stack + frame.proof_symbol]
				if a1 == 0 then
					a0 = mem64[cfg + CFG_IN]
					if a0 == 0 then
						goto .pva_prove_ok
					end
					t0 = mem8[a0]
					if t0 == '-' then
						t0 = mem8[a0 + 1]
						if t0 == 0 then
							goto .pva_prove_ok
						end
					end
					invoke ends_with_asm
					if r0 ~= 0 then
						goto .pva_prove_ok
					end
					a0 = mem64[cfg + CFG_IN]
					invoke sys.strlen
					if r0 >=u 6 then
						t0 = r0
						t0 -= 6
						a0 = mem64[cfg + CFG_IN]
						a0 += t0
						addr.near @a1, str_dot_hydro
						invoke sys.streq
						if r0 ~= 0 then
							goto .pva_prove_ok
						end
					end
					a0 = mem64[cfg + CFG_IN]
					invoke sys.file_exists
					if r0 ~= 0 then
						goto .pva_prove_ok
					end
					a1 = mem64[cfg + CFG_IN]
					t0 = 0
					mem64[cfg + CFG_IN] = t0
				end
				t0 = mem64[state + sapphire.ST_ONLY_LEN]
				if t0 ~= 0 then
					goto .pva_extra
				end
				a0 = OPT_ONLY
				a2 = cfg
				invoke apply_extra_val_opt
				goto .pva_ret
				.pva_prove_ok:
				r0 = PARSE_OK
				goto .pva_ret
			end
			if vbit == VERB_VERSION then
				r0 = PARSE_OK
				goto .pva_ret
			end
			if vbit == VERB_STD_MANIFEST then
				t0 = mem64[cfg + CFG_FLAGS]
				t1 = t0
				t1 &= CFGF_WRITE | CFGF_CHECK
				if t1 == CFGF_WRITE | CFGF_CHECK then
					a0 = 2
					addr.near @a1, msg_man_both
					invoke sys.write_cstr
					r0 = PARSE_ERR
					goto .pva_ret
				end
				r0 = PARSE_OK
				goto .pva_ret
			end
			t1 = VERB_TEST
			if vbit == t1 then
				r0 = PARSE_OK
				goto .pva_ret
			end
			t1 = VERB_API
			if vbit == t1 then
				r0 = PARSE_OK
				goto .pva_ret
			end
			movi @t1, VB_MULTI
			t0 = vbit
			t0 &= t1
			if t0 ~= 0 then
				r0 = PARSE_OK
				goto .pva_ret
			end
			t0 = mem64[cfg + CFG_IN]
			if t0 == 0 then
				movi @t1, VB_BUILD | VERB_FMT
				t1 &= vbit
				if t1 ~= 0 then
					r0 = PARSE_OK
					goto .pva_ret
				end
				a0 = 2
				addr.near @a1, msg_missing_in
				invoke sys.write_cstr
				r0 = PARSE_ERR
				goto .pva_ret
			end
			if vbit == VERB_DISASM then
				t0 = mem64[cfg + CFG_BITS_EXP]
				if t0 == 0 then
					a0 = mem64[state + sapphire.ST_ABI]
					invoke sapphire.abi_profile
					t0 = mem64[r0 + sapphire.AP_WORD]
					t0 <<= 3
					mem64[state + sapphire.ST_DIS_BITS] = t0
				else
					t1 = mem64[state + sapphire.ST_ARCH]
					if t1 == sapphire.ARCH_AARCH64 then
						a0 = 2
						addr.near @a1, msg_bits_a64
						invoke sys.write_cstr
						r0 = PARSE_ERR
						goto .pva_ret
					end
				end
			end
			if vbit == VERB_EXPAND then
				t0 = mem64[cfg + CFG_OUT]
				mem64[state + sapphire.ST_EXPAND_OUT] = t0
			end
			r0 = PARSE_OK

			.pva_ret:
		end
		ret
	end

// ============================================================================
// CLI String & Descriptor Tables
// ============================================================================

str_v_run: byte "run", 0
str_v_fmt: byte "fmt", 0
str_v_plan: byte "plan", 0
str_dot_hydro: byte ".hydro", 0
str_v_build:    byte "build", 0
str_v_check:    byte "check", 0
str_v_advise:   byte "advise", 0
str_v_disasm1:  byte "disassemble", 0
str_v_disasm2:  byte "disasm", 0
str_v_expand:   byte "expand", 0
str_v_version:  byte "version", 0
str_v_ver_l:    byte "--version", 0
str_v_ver_s:    byte "-V", 0
str_v_stdman:   byte "std-manifest", 0
str_v_sign:     byte "sign", 0
str_v_verify:   byte "verify", 0
str_v_inspect:  byte "inspect", 0
str_v_status:   byte "status", 0
str_v_update:   byte "update", 0
str_v_test:     byte "test", 0
str_v_api:      byte "api", 0
str_v_query:    byte "query", 0
str_v_scaffold: byte "scaffold", 0
str_v_fix:      byte "fix", 0
str_v_serve:    byte "serve", 0
str_v_project:  byte "project", 0
str_v_prove:    byte "prove", 0
str_v_export:   byte "export", 0
str_v_h:        byte "-h", 0
str_v_help:     byte "--help", 0
str_v_help_all: byte "--help-all", 0
str_v_exe:      byte "exe", 0
str_v_new:      byte "new", 0

str_q_abi:      byte "abi", 0
str_q_ident:    byte "ident", 0
str_q_symbol:   byte "symbol", 0
str_q_state:    byte "state", 0
str_q_scope:    byte "scope", 0
str_q_cost:     byte "cost", 0

str_o_help:     byte "--help", 0
str_o_help_all: byte "--help-all", 0
str_o_all:      byte "--all", 0
str_o_debug:    byte "--debug", 0
str_o_prove:    byte "--prove", 0
str_o_fmt_only: byte "--fmt-only", 0
str_o_profile:  byte "--profile", 0
str_prof_fast:   byte "fast", 0
str_prof_strict: byte "strict", 0
str_prof_stdlib: byte "stdlib", 0
str_prof_verified: byte "verified", 0
str_o_trans_val: byte "--trans-val", 0
str_o_no_cache:  byte "--no-cache", 0
str_o_no_image_cache: byte "--no-image-cache", 0
str_o_cache_report: byte "--cache-report", 0
str_o_cache_dir: byte "--cache-dir", 0
str_o_jobs:      byte "--jobs", 0
str_o_force_all_passes: byte "--force-all-passes", 0
str_o_no_legacy_hydro_text: byte "--no-legacy-hydro-text", 0
str_def_bin:      byte "a.bin", 0
str_conv_hydro:   byte "src/main.hydro", 0
str_conv_asm:     byte "src/main.asm", 0
str_conv_main:    byte "main", 0
str_build_pfx:    byte "build/", 0
str_slash_sep:    byte "/", 0
msg_bin_indent:   byte "  ", 0
msg_nl:           byte "\n", 0
msg_bad_default:  byte "error: [project].default references an unknown binary\n", 0
msg_multi_bin:    byte "error: multiple binaries declared; specify one or set [project].default:\n", 0
msg_both_conv:    byte "error: both src/main.hydro and src/main.asm exist; specify an input file or declare [bin.<name>] in sapphire.toml\n", 0
msg_all_input:    byte "error: cannot combine --all with an explicit input or binary name\n", 0
msg_all_empty:    byte "error: --all requires at least one [bin.<name>] in sapphire.toml\n", 0
msg_unk_bin:      byte "error: unknown binary or missing file: ", 0
msg_avail_bins:   byte "\nAvailable binaries:\n", 0
str_host_abi:
if_abi darwin_a64
	byte "darwin_a64", 0
elseif_arch aarch64
	byte "aapcs64", 0
else
	byte "sysv_x64", 0
end
str_def_obj:      byte "a.o", 0
str_def_exe:      byte "a.exe", 0
str_dot_defogger: byte ".defogger", 0
str_o_target:   byte "--target", 0
str_o_gpu:      byte "--gpu", 0
str_o_emit:     byte "--emit", 0
str_o_prune:    byte "--prune", 0
str_o_noprune:  byte "--no-prune", 0
str_o_std:      byte "--std", 0
str_o_include:  byte "--include", 0
str_o_define:   byte "--define", 0
str_o_output:   byte "--output", 0
str_o_defogger: byte "--defogger", 0
str_o_map:      byte "--map", 0
str_o_list:     byte "--list", 0
str_o_deps:     byte "--deps", 0
str_o_link_report: byte "--link-report", 0
str_o_remap:    byte "--remap-path", 0
str_o_contracts: byte "--contracts", 0
str_o_nosimd:    byte "--no-simd", 0
str_o_explain:   byte "--explain", 0
str_o_intent:    byte "--intent", 0
str_o_lint:      byte "--lint", 0
str_o_fmt:       byte "--fmt", 0
str_o_fix:       byte "--fix", 0
str_o_unsafe:    byte "--unsafe", 0
str_o_diff:      byte "--diff", 0
str_o_all_files: byte "--all-files", 0
str_o_pin_safe:  byte "--pin-safe", 0
str_o_no_lint:   byte "--no-lint", 0
str_o_no_fmt:    byte "--no-fmt", 0
str_o_toml:      byte "--toml", 0
str_o_write:     byte "--write", 0
str_o_check:     byte "--check", 0
str_o_embed_src: byte "--embed-source", 0
str_o_hide:      byte "--hide", 0
str_o_format:   byte "--format", 0
str_o_bits:     byte "--bits", 0
str_o_org:      byte "--org", 0
str_o_key:      byte "--key", 0
str_o_trust:    byte "--trust", 0
str_o_pubkey:   byte "--pubkey", 0
str_o_req_trust: byte "--require-trust", 0
str_o_dry_run:      byte "--dry-run", 0
str_o_verify_ctr:   byte "--verify-contracts", 0
str_o_allow_major:  byte "--allow-major", 0
str_o_source_root:  byte "--source-root", 0
str_o_out_dir:      byte "--out-dir", 0
str_o_sign_macho:   byte "--sign-macho", 0
str_o_dllexport:    byte "--dllexport", 0
str_o_fuzz_cov:     byte "--fuzz-cov", 0
str_o_keep_tmp:     byte "--keep-tmp", 0
str_o_filter:       byte "--filter", 0
str_o_qemu:         byte "--qemu", 0
str_o_check_unemit: byte "--check-unemitted", 0
str_o_ct_steps:     byte "--contract-steps", 0
str_o_fail_only:    byte "--failures-only", 0
str_o_json:         byte "--json", 0
str_o_mcp:          byte "--mcp", 0
str_o_only:         byte "--only", 0
str_o_std_pin:      byte "--std-pin", 0
str_o_pin:          byte "--pin", 0
str_o_base_dir:     byte "--base-dir", 0
str_o_equiv:        byte "--equiv", 0
str_o_opt_equiv:    byte "--opt-equiv", 0
str_o_check_mem:    byte "--check-mem", 0
str_o_check_arith:  byte "--check-arith", 0
str_o_check_ct:     byte "--check-ct", 0
str_o_bmc:          byte "--bmc", 0
str_o_emit_smt:     byte "--emit-smt", 0
str_o_solver:       byte "--solver", 0
str_o_cross_check:  byte "--cross-check", 0
str_o_emit_vapor:   byte "--emit-vapor", 0
str_o_solver_budget: byte "--solver-budget", 0
str_o_timeout:      byte "--timeout", 0
str_o_header:       byte "--header", 0
str_o_def:          byte "--def", 0
str_o_emit_asm:     byte "--emit-asm", 0
str_o_freestanding: byte "--freestanding", 0
str_o_allow_nonc:   byte "--allow-non-c-abi", 0
str_o_allow_contract_violations: byte "--allow-contract-violations", 0
str_o_fix_ct:       byte "--fix-contracts", 0
str_o_search:       byte "--search", 0
str_o_prefix:       byte "--prefix", 0
str_o_in:           byte "--in", 0
str_o_out:          byte "--out", 0
str_o_save:         byte "--save", 0
str_o_locals:       byte "--locals", 0
str_o_hydro:        byte "--hydro", 0
str_o_fields:       byte "--fields", 0
str_o_layout:       byte "--layout", 0
str_o_layer:        byte "--layer", 0
str_o_regions:      byte "--regions", 0
str_o_opt:          byte "--opt", 0
str_o_opt_stats:    byte "--opt-stats", 0
str_o_opt_disable:  byte "--opt-disable", 0
str_o_opt_only:     byte "--opt-only", 0
str_opt_none:       byte "none", 0
str_opt_safe:       byte "safe", 0
str_opt_max:        byte "max", 0
str_op_rewrite:     byte "rewrite", 0
str_op_inline:      byte "inline", 0
str_op_peephole:    byte "peephole", 0
str_op_branch_inv:  byte "branch_inv", 0
str_op_jump_thread: byte "jump_thread", 0
str_op_lowreg:      byte "lowreg", 0
str_op_loop_rot:    byte "loop_rot", 0
str_op_loop_align:  byte "loop_align", 0
str_op_cmov:        byte "cmov", 0
str_op_cfg_fold:    byte "cfg_fold", 0
msg_bad_opt_pass:   byte "error: unknown --opt-disable/--opt-only pass (expected rewrite|inline|peephole|branch_inv|jump_thread|lowreg|loop_rot|loop_align|cmov|cfg_fold)", 10, 0

str_tgt_x86:        byte "x86", 0
str_tgt_aarch64:    byte "aarch64", 0

str_gpu_a7xx:   byte "adreno_a7xx", 0
str_gpu_rdna2:  byte "amd_rdna2", 0
str_gpu_rdna3:  byte "amd_rdna3", 0
str_gpu_spv:    byte "spirv10", 0
str_gpu_ir:     byte "shader_ir", 0
str_gpu_msl:    byte "apple_msl", 0
str_gpu_dxil:   byte "dxil", 0
str_gpu_csse2:  byte "cpu_x64_sse2", 0
str_gpu_cavx2:  byte "cpu_x64_avx2", 0
str_gpu_cneon:  byte "cpu_a64_neon", 0
str_gpu_cpu:    byte "cpu", 0
str_gpu_xe:     byte "intel_xe", 0
str_gpu_gen9:   byte "intel_gen9", 0
str_gpu_gen12:  byte "intel_gen12", 0
str_gpu_xe2:    byte "intel_xe2", 0
str_gpu_nv80:   byte "nvidia_sm80", 0
str_gpu_nv30:   byte "nvidia_sm30", 0
str_gpu_nv35:   byte "nvidia_sm35", 0
str_gpu_nv50:   byte "nvidia_sm50", 0

str_emit_bin:    byte "bin", 0
str_emit_obj:    byte "obj", 0
str_emit_exe:     byte "exe", 0
str_emit_exe_lib: byte "exe-lib", 0
str_fmt_listing: byte "listing", 0
str_fmt_asm:     byte "asm", 0

align 8
help_tbl:
	qword VERB_BUILD, help_build - help_tbl
	qword VERB_RUN, help_run - help_tbl
	qword VERB_CHECK, help_check - help_tbl
	qword VERB_PROVE, help_prove - help_tbl
	qword VERB_FMT, help_fmt - help_tbl
	qword VERB_FIX, help_fix - help_tbl
	qword VERB_TEST, help_test - help_tbl
	qword VERB_INSPECT | VERB_API | VERB_QUERY | VERB_DISASM, help_inspect - help_tbl
	qword VERB_PLAN, help_plan - help_tbl
	qword VERB_SCAFFOLD, help_new - help_tbl
	qword VERB_SIGN | VERB_VERIFY | VERB_STATUS | VERB_UPDATE, help_exe - help_tbl
	qword VERB_SERVE, help_serve - help_tbl
	qword VERB_VERSION, help_version - help_tbl
	qword 0, msg_usage - help_tbl

help_build:
	byte "Examples:\n  sapphire build app --debug\n  sapphire build src/main.asm -t sysv_x64 -o app\n\n"
	byte "Usage: sapphire build [bin|file] [--all] [-t ABI] [-o FILE] [--debug] [--opt none|safe|max] [--no-cache] [--no-image-cache] [--cache-dir DIR] [--cache-report [FILE]] [-j N] [--force-all-passes] [--no-legacy-hydro-text]\n"
	byte "Build a source file or sapphire.toml targets; all [bin.*] targets are built when no default is set. --all selects all explicitly. --debug adds a .defogger sidecar.\n"
	byte "Hydro runs in-process by default. Set [tools].hydro only for a legacy external compiler.\n", 0
help_run:
	byte "Examples:\n  sapphire run\n  sapphire run app -- --verbose input.txt\n\n"
	byte "Usage: sapphire run [bin|file] [--debug] [--no-cache] [--no-image-cache] [--cache-dir DIR] [--cache-report [FILE]] [-j N] [--force-all-passes] [-- args...]\n"
	byte "Build and run the program. Everything after -- goes to the program unchanged.\n", 0
help_check:
	byte "Examples:\n  sapphire check src/main.asm\n  sapphire check --profile strict --only add src/main.asm\n\n"
	byte "Usage: sapphire check [--profile fast|strict|stdlib|verified] [--contracts] [--prove] [--trans-val] [--cross-check PATH] [--emit-vapor FILE] [--solver-budget N] [--no-cache] [--no-image-cache] [--cache-dir DIR] [--cache-report [FILE]] [-j N] [--force-all-passes] [--no-legacy-hydro-text] [--json] <file|->\n"
	byte "Check contracts, lint and formatting. --prove also requests formal verification.\n", 0
help_prove:
	byte "Examples:\n  sapphire prove writer.put_byte\n  sapphire prove src/main.asm add --json\n\n"
	byte "Usage: sapphire prove [file] [symbol] [--only SYMBOL] [-t ABI] [--trans-val] [--solver PATH] [--cross-check PATH] [--emit-vapor FILE] [--solver-budget N] [--no-cache] [--no-image-cache] [--cache-dir DIR] [--cache-report [FILE]] [-j N] [--json]\n"
	byte "Select proofs by positional symbol or --only. No matching proofs is an error.\n", 0
help_fmt:
	byte "Examples:\n  sapphire fmt --diff src/main.asm\n  sapphire fmt --write src/main.asm\n\n"
	byte "Usage: sapphire fmt [file] [--diff|--write] [--json]\n"
	byte "Preview formatting only. Use --write to update the source.\n", 0
help_fix:
	byte "Examples:\n  sapphire fix --diff src/main.asm\n  sapphire fix --write --fix-contracts src/main.asm\n\n"
	byte "Usage: sapphire fix <file> [--diff|--write] [--fmt-only] [--fix-contracts] [--json]\n"
	byte "Preview proof-gated repairs. Only --write changes the file.\n", 0
help_test:
	byte "Examples:\n  sapphire test tests/\n  sapphire test tests/ -t sysv_x64,aapcs64 --json\n\n"
	byte "Usage: sapphire test [path|dir] [--filter TEXT] [-t ABI,...] [--qemu PATH] [--json]\n"
	byte "Run tests natively or with QEMU.\n", 0
help_inspect:
	byte "Examples:\n  sapphire inspect plan app\n  sapphire inspect api --search display_width\n\n"
	byte "Usage: sapphire inspect <plan|api|abi|ident|symbol|state|scope|cost|disasm> [args...]\n"
	byte "Inspect build settings (supports --no-image-cache, --cache-report), APIs, ABI mappings, source, costs or instructions.\n", 0
help_plan:
	byte "Examples:\n  sapphire inspect plan\n  sapphire inspect plan app --json\n\n"
	byte "Usage: sapphire inspect plan [bin|file] [--all] [-t ABI] [-o FILE] [--no-cache] [--no-image-cache] [--cache-dir DIR] [--cache-report [FILE]] [-j N] [--force-all-passes] [--no-legacy-hydro-text] [--json]\n"
	byte "Show resolved build settings, cache, passes, workers, inputs and outputs.\n", 0
help_new:
	byte "Examples:\n  sapphire new project hello\n  sapphire new routine add --in 2 --out 1\n\n"
	byte "Usage: sapphire new <project|routine|struct|module|contract> [args...] [--json]\n"
	byte "Create a project in a new directory or print a source template.\n", 0
help_exe:
	byte "Examples:\n  sapphire exe inspect app.exe\n  sapphire exe verify app.exe\n\n"
	byte "Usage: sapphire exe <sign|verify|inspect|status|update> [options] <file>\n"
	byte "Manage EXE1 packages and their signatures.\n", 0
help_serve:
	byte "Examples:\n  sapphire serve\n  sapphire serve --mcp\n\n"
	byte "Usage: sapphire serve [--mcp]\nStart a JSON-RPC 2.0 or MCP server on standard input and output.\n", 0
help_version:
	byte "Examples:\n  sapphire version\n  sapphire version --json\n\n"
	byte "Usage: sapphire version [--toml|--json]\nPrint toolchain and standard library versions.\n", 0

msg_usage:
	byte "Sapphire Assembly Toolchain\n"
	byte "Usage: sapphire <verb> [options] [args...]\n\n"
	byte "Core verbs:\n"
	byte "  build [bin|file]            Build a source file or sapphire.toml target\n"
	byte "  run [bin|file] [-- args...] Build and run, forwarding arguments after --\n"
	byte "  prove [file] [symbol]       Verify matching proofs with an SMT solver\n"
	byte "  fmt [file]                  Preview formatting or apply it with --write\n"
	byte "  check [options] <file.asm>  Verify contracts, lint, formatting, or formal proofs (--prove)\n"
	byte "  fix   [options] <file.asm>  Proof-gated transactional repair (--write, --diff, --fmt-only)\n"
	byte "  test  [path|dir]            Run portable native/QEMU test suites\n"
	byte "  inspect <subcmd> [args...]  Introspect: api | abi | ident | symbol | state | scope | cost | disasm\n"
	byte "  inspect plan [bin|file]     Show resolved build settings and outputs\n"
	byte "  new project <name>          Create a project with src/main.hydro\n"
	byte "  new <kind> [args...]        Scaffold: routine | struct | module | contract\n"
	byte "  exe <subcmd> [args...]      EXE1 packages: sign | verify | inspect | status | update\n"
	byte "  serve [--mcp]               Warm JSON-RPC 2.0 / MCP stdio server\n"
	byte "  version [--toml|--json]     Print toolchain & stdlib version\n\n"
	byte "Common options:\n"
	byte "  -t, --target <ABI[,...]>    List targets with 'sapphire inspect abi'\n"
	byte "  -o, --output <FILE>         Output path (build)\n"
	byte "      --debug                 Auto-emit <out>.defogger provenance sidecar (build)\n"
	byte "      --opt <none|safe|max>   CFG-proven peephole & uArch optimizer (build)\n"
	byte "  -G, --gpu <GPU>             GPU shader target (amd_rdna2/3, adreno_a7xx, apple_msl, ...)\n"
	byte "      --profile <P>           Check/fix profile: fast | strict | stdlib | verified\n"
	byte "      --prove                 Run formal SMT proof checker (check)\n"
	byte "      --write | --diff        Apply or preview repairs (fix)\n"
	byte "      --json                  Emit structured JSON output\n"
	byte "  -h, --help                  Show this reference or use sapphire <verb> --help\n"
	byte "      --help-all              Show full legacy & advanced option catalog\n\n"
	byte "Project manifest:\n"
	byte "  Auto-discovers sapphire.toml upwards ([project], [check], [packages], [bin.<name>],\n"
	byte "  [tools], [defogger]). CLI flags always override sapphire.toml defaults.\n", 0

msg_usage_all:
	byte "Sapphire Assembly Toolchain (Full Reference)\n"
	byte "Usage:\n"
	byte "  sapphire build [options] <input.asm|input.hydro>\n"
	byte "  sapphire check [options] <input.asm>\n"
	byte "  sapphire advise [options] <input.asm>\n"
	byte "  sapphire disassemble|disasm [options] <input.bin>\n"
	byte "  sapphire expand [options] <input.asm>\n"
	byte "  sapphire version [--toml | --json] [-S <DIR>]\n"
	byte "  sapphire std-manifest [--write | --check] [-S <DIR>]\n"
	byte "  sapphire sign <in.exe> -o <out.exe> --key <FILE> --trust <vendor|local>\n"
	byte "  sapphire verify <file.exe> --pubkey <FILE> [--require-trust <vendor|local>]\n"
	byte "  sapphire inspect <file.exe> [--toml]\n"
	byte "  sapphire status <file-or-dir> [--toml] [--source-root <DIR>] [-S <DIR>]\n"
	byte "  sapphire update <file-or-dir> [--dry-run] [--verify-contracts] [--out-dir <DIR>] [--source-root <DIR>] [--allow-major] [-S <DIR>]\n"
	byte "  sapphire test [path|dir] [--target <ABI>[,<ABI>...]] [--filter <SUBSTR>] [--qemu <PATH>] [--keep-tmp] [--json]\n"
	byte "  sapphire api [file.asm] [--filter <SUBSTR>] [--search <SUBSTR>] [--json] [-S <DIR>]\n"
	byte "  sapphire query <abi|ident|symbol|state|scope|cost> [args...] [--target <ABI,...>] [--json]\n"
	byte "  sapphire scaffold <contract|routine|struct|module> [args...] [--target <ABI,...>] [--json]\n"
	byte "  sapphire fix [options] <input.asm>\n"
	byte "  sapphire prove [options] <input.asm>\n"
	byte "  sapphire export [options] <spec>... [-o <out.o|out.obj>]\n"
	byte "        Export verifies assembled contracts by default; --allow-contract-violations overrides VIOLATED.\n"
	byte "  sapphire project <open|apply> <file.asm> <sym> [options]\n"
	byte "  sapphire serve [--mcp]\n"
	byte "\nCommon options:\n"
	byte "  -h, --help                  Show this help and exit\n"
	byte "  -t, --target <TARGET>       x86, aarch64 or a profile from 'sapphire inspect abi'\n"
	byte "\nAssembly options (build, check, advise, expand):\n"
	byte "  -G, --gpu <GPU>             adreno_a7xx|amd_rdna2|amd_rdna3|spirv10|shader_ir|apple_msl|dxil|intel_gen9|intel_gen12|intel_xe|intel_xe2|nvidia_sm80|nvidia_sm50|nvidia_sm35|nvidia_sm30|cpu|cpu_x64_sse2|cpu_x64_avx2|cpu_a64_neon\n"
	byte "  -e, --emit <bin|obj>        Output format (default: bin)\n"
	byte "      --opt <none|safe|max>   CFG-proven peephole & uArch optimizer (default: none)\n"
	byte "  -p, --prune                 Enable dead-code pruning (default for build)\n"
	byte "  -P, --no-prune              Disable dead-code pruning\n"
	byte "  -S, --std <DIR>             Override std library directory\n"
	byte "  -I, --include <DIR>         Add include search directory (repeatable)\n"
	byte "  -D, --define <NAME[=INT]>   Define preprocessor symbol (repeatable)\n"
	byte "\nBuild options:\n"
	byte "  -o, --output <FILE>         Output file (default: a.bin or a.o)\n"
	byte "  -g, --defogger <FILE>       Write defogger provenance sidecar\n"
	byte "  -m, --map <FILE>            Write symbol map ('-' for stdout)\n"
	byte "  -l, --list <FILE>           Write disassembly listing ('-' for stdout)\n"
	byte "  -d, --deps <FILE>           Write Makefile dependency file\n"
	byte "      --link-report <FILE>    Write deterministic link plan report\n"
	byte "  -r, --remap-path <OLD=NEW>  Remap source path prefix (repeatable)\n"
	byte "      --embed-source          Embed LZ4 source capsule (RBY1) in EXE1 DEP0\n"
	byte "      --sign-macho            Append Apple ad-hoc SHA-256 LC_CODE_SIGNATURE to Mach-O output\n"
	byte "      --dllexport             Emit COFF .drectve /EXPORT directives for exported symbols\n"
	byte "      --fuzz-cov              Instrument portable do-block branches with 64 KiB edge bitmap\n"
	byte "      --no-cache              Disable incremental build/proof/session caching\n"
	byte "      --no-image-cache        Bypass whole-image cache (exercise fragment/relink path)\n"
	byte "      --cache-dir <DIR>       Override incremental cache directory\n"
	byte "      --cache-report [FILE]   Emit observed incremental cache JSON report (stderr or FILE)\n"
	byte "  -j, --jobs <N>              Parallel worker count (integer >= 1; default: auto)\n"
	byte "      --force-all-passes      Run all optimizer passes even when facts allow skipping\n"
	byte "      --no-legacy-hydro-text  Require strict direct Hydro lowering (forbid generated text fallback)\n"
	byte "\nCheck / Advise options:\n"
	byte "  -c, --contracts             Print full contract verification table\n"
	byte "  -x, --explain               Print detailed finding explanations\n"
	byte "  -i, --intent                Print intent analysis (advise only)\n"
	byte "      --lint                  Run style & hygiene linter\n"
	byte "      --fmt                   Check or apply canonical single-tab formatting\n"
	byte "      --pin-safe              Enforce pin-register safety (r15/x28)\n"
	byte "      --no-lint, --no-fmt     Disable linter or formatter checks\n"
	byte "      --fix                   Apply safe fixes / formatting in place (advise only)\n"
	byte "      --unsafe                Allow Tier-2 fixes with --fix (advise only)\n"
	byte "      --diff                  Preview fixes / formatting as unified diff (advise only)\n"
	byte "      --all-files             Also apply fixes/formatting to imported local files (advise only)\n"
	byte "      --check-unemitted       Auto-emit unemitted regions for standalone library validation\n"
	byte "      --std-pin               Inject standard pin rt (r15/x28) for standalone std/ proofs\n"
	byte "      --pin <NAME>            Inject synthetic pin (r15/x28) for standalone proofs (repeatable)\n"
	byte "      --only <SYM[,SYM...]>   Scope verification to named symbol(s) (repeatable)\n"
	byte "      --base-dir <DIR>        Base directory for relative imports when reading stdin '-'\n"
	byte "      --fix-contracts         Auto-repair safe volatile clobber/stack_max contract drift (advise only)\n"
	byte "      --contract-steps <N>    Override per-function contract analysis step budget (default: 32768)\n"
	byte "      --failures-only         Suppress [PROVEN] contract lines (report only VIOLATED/UNPROVEN)\n"
	byte "      --json                  Emit structured JSON output\n"
	byte "  -H, --hide <RULE>           Hide advisory rule (repeatable)\n"
	byte "\nExpand options:\n"
	byte "  -o, --output <FILE>         Output file (default: stdout, '-' for stdout)\n"
	byte "  -r, --remap-path <OLD=NEW>  Remap source path prefix (repeatable)\n"
	byte "\nDisassemble options:\n"
	byte "  -o, --output <FILE>         Output file (default: stdout)\n"
	byte "  -f, --format <listing|asm>  Output format (default: listing)\n"
	byte "  -b, --bits <16|32|64>       x86 bitness (default: target mode)\n"
	byte "  -O, --org <ADDR>            Base origin address (default: 0)\n", 0

msg_missing_in: byte "error: missing input file (specify a file, a [bin.<name>], or create src/main.hydro or src/main.asm)\n", 0
msg_extra_pos:  byte "error: unexpected extra positional argument\n", 0
msg_bad_opt:    byte "error: invalid option or missing option argument\n", 0
msg_bad_target: byte "error: unknown target (use x86, aarch64, or an ABI from 'sapphire inspect abi')\n", 0
msg_bad_gpu:    byte "error: unknown GPU target (expected adreno_a7xx, amd_rdna2, amd_rdna3, spirv10, shader_ir, apple_msl, dxil, intel_gen9, intel_gen12, intel_xe, intel_xe2, nvidia_sm80, nvidia_sm50, nvidia_sm35, nvidia_sm30, cpu, cpu_x64_sse2, cpu_x64_avx2, or cpu_a64_neon)\n", 0
msg_bad_emit:   byte "error: invalid emit format (expected 'bin', 'obj', 'exe', or 'exe-lib')\n", 0
msg_bad_opt_lvl: byte "error: invalid --opt level (expected 'none', 'safe', or 'max')\n", 0
msg_bad_profile: byte "error: invalid --profile (expected 'fast', 'strict', 'stdlib', or 'verified')\n", 0
msg_bad_format: byte "error: invalid disassemble format (expected 'listing' or 'asm')\n", 0
msg_bad_bits:   byte "error: invalid bits value (expected 16, 32, or 64)\n", 0
msg_bad_jobs:   byte "error: invalid --jobs value (expected integer >= 1)\n", 0
msg_bits_a64:   byte "error: --bits is only valid for x86 targets\n", 0
msg_man_both:   byte "error: --write and --check cannot be used together\n", 0

align 8
verb_tbl:
	qword str_v_run - verb_tbl, VERB_RUN
	qword str_v_fmt - verb_tbl, VERB_FMT
	qword str_v_build - verb_tbl,   VERB_BUILD
	qword str_v_check - verb_tbl,   VERB_CHECK
	qword str_v_advise - verb_tbl,  VERB_ADVISE
	qword str_v_disasm1 - verb_tbl, VERB_DISASM
	qword str_v_disasm2 - verb_tbl, VERB_DISASM
	qword str_v_expand - verb_tbl,  VERB_EXPAND
	qword str_v_version - verb_tbl, VERB_VERSION
	qword str_v_ver_l - verb_tbl,   VERB_VERSION
	qword str_v_ver_s - verb_tbl,   VERB_VERSION
	qword str_v_stdman - verb_tbl,  VERB_STD_MANIFEST
	qword str_v_sign - verb_tbl,    VERB_SIGN
	qword str_v_verify - verb_tbl,  VERB_VERIFY
	qword str_v_inspect - verb_tbl, VERB_INSPECT
	qword str_v_status - verb_tbl,  VERB_STATUS
	qword str_v_update - verb_tbl,  VERB_UPDATE
	qword str_v_test - verb_tbl,     VERB_TEST
	qword str_v_api - verb_tbl,      VERB_API
	qword str_v_query - verb_tbl,    VERB_QUERY
	qword str_v_scaffold - verb_tbl, VERB_SCAFFOLD
	qword str_v_fix - verb_tbl,      VERB_FIX
	qword str_v_serve - verb_tbl,    VERB_SERVE
	qword str_v_project - verb_tbl,  VERB_PROJECT
	qword str_v_prove - verb_tbl,    VERB_PROVE
	qword str_v_export - verb_tbl,   VERB_EXPORT
	qword str_v_h - verb_tbl,       VERB_HELP
	qword str_v_help - verb_tbl,    VERB_HELP
	qword 0, 0

gpu_tbl:
	qword str_gpu_a7xx - gpu_tbl,  sapphire.GPU_ADRENO_A7XX
	qword str_gpu_rdna2 - gpu_tbl, sapphire.GPU_AMD_RDNA2
	qword str_gpu_rdna3 - gpu_tbl, sapphire.GPU_AMD_RDNA3
	qword str_gpu_spv - gpu_tbl,   sapphire.GPU_SPIRV10
	qword str_gpu_ir - gpu_tbl,    sapphire.GPU_SHADER_IR
	qword str_gpu_msl - gpu_tbl,   sapphire.GPU_APPLE_MSL
	qword str_gpu_xe - gpu_tbl,    sapphire.GPU_INTEL_XE
	qword str_gpu_gen9 - gpu_tbl,  sapphire.GPU_INTEL_GEN9
	qword str_gpu_gen12 - gpu_tbl, sapphire.GPU_INTEL_GEN12
	qword str_gpu_xe2 - gpu_tbl,   sapphire.GPU_INTEL_XE2
	qword str_gpu_nv80 - gpu_tbl,  sapphire.GPU_NVIDIA_SM80
	qword str_gpu_nv30 - gpu_tbl,  sapphire.GPU_NVIDIA_SM30
	qword str_gpu_nv35 - gpu_tbl,  sapphire.GPU_NVIDIA_SM35
	qword str_gpu_nv50 - gpu_tbl,  sapphire.GPU_NVIDIA_SM50
	qword str_gpu_dxil - gpu_tbl,  sapphire.GPU_DXIL
	qword str_gpu_csse2 - gpu_tbl, sapphire.GPU_CPU_SSE2
	qword str_gpu_cavx2 - gpu_tbl, sapphire.GPU_CPU_AVX2
	qword str_gpu_cneon - gpu_tbl, sapphire.GPU_CPU_NEON
	qword str_gpu_cpu - gpu_tbl,   sapphire.GPU_CPU_SSE2
	qword 0, 0

// Option table: (opt_id, short_ch, long_off, flags, verbs_mask) - 40 bytes per entry
opt_tbl:
	qword OPT_HELP,      'h', str_o_help - opt_tbl,      0,               VB_HELP
	qword OPT_HELP_ALL,   0,  str_o_help_all - opt_tbl,  0,               VB_HELP
	qword OPT_ALL,        0,  str_o_all - opt_tbl,       0,               VERB_BUILD | VERB_PLAN
	qword OPT_DEBUG,      0,  str_o_debug - opt_tbl,     0,               VB_BUILD
	qword OPT_PROVE,      0,  str_o_prove - opt_tbl,     0,               VERB_CHECK
	qword OPT_TRANS_VAL,  0,  str_o_trans_val - opt_tbl, 0,               VERB_PROVE | VERB_CHECK
	qword OPT_FMT_ONLY,   0,  str_o_fmt_only - opt_tbl,  0,               VERB_FIX
	qword OPT_PROFILE,    0,  str_o_profile - opt_tbl,   OF_VAL,          VERB_CHECK | VERB_ADVISE | VERB_FIX | VERB_PROVE | VERB_PLAN
	qword OPT_TARGET,    't', str_o_target - opt_tbl,    OF_VAL,          VB_ALL
	qword OPT_GPU,       'G', str_o_gpu - opt_tbl,       OF_VAL,          VB_COMPILE
	qword OPT_EMIT,      'e', str_o_emit - opt_tbl,      OF_VAL,          VB_COMPILE
	qword OPT_DLLEXPORT,  0,  str_o_dllexport - opt_tbl, 0,               VB_ASM
	qword OPT_OPT,        0,  str_o_opt - opt_tbl,       OF_VAL,          VB_COMPILE
	qword OPT_OPT_STATS,  0,  str_o_opt_stats - opt_tbl, 0,               VB_COMPILE
	qword OPT_OPT_DISABLE, 0, str_o_opt_disable - opt_tbl, OF_VAL,        VB_COMPILE
	qword OPT_OPT_ONLY,   0,  str_o_opt_only - opt_tbl,  OF_VAL,          VB_COMPILE
	qword OPT_PRUNE,     'p', str_o_prune - opt_tbl,     0,               VB_COMPILE
	qword OPT_NO_PRUNE,  'P', str_o_noprune - opt_tbl,   0,               VB_COMPILE
	qword OPT_STD,       'S', str_o_std - opt_tbl,       OF_VAL,          VB_STD
	qword OPT_INCLUDE,   'I', str_o_include - opt_tbl,   OF_VAL|OF_GLUED, VB_COMPILE | VERB_FMT
	qword OPT_DEFINE,    'D', str_o_define - opt_tbl,    OF_VAL|OF_GLUED, VB_COMPILE
	qword OPT_OUTPUT,    'o', str_o_output - opt_tbl,    OF_VAL,          VB_OUT
	qword OPT_DEFOGGER,  'g', str_o_defogger - opt_tbl,  OF_VAL,          VERB_BUILD
	qword OPT_MAP,       'm', str_o_map - opt_tbl,       OF_VAL,          VERB_BUILD
	qword OPT_LIST,      'l', str_o_list - opt_tbl,      OF_VAL,          VERB_BUILD
	qword OPT_DEPS,      'd', str_o_deps - opt_tbl,      OF_VAL,          VERB_BUILD
	qword OPT_LINK_REPORT, 0,  str_o_link_report - opt_tbl, OF_VAL,        VERB_BUILD
	qword OPT_EMBED_SRC,  0,   str_o_embed_src - opt_tbl,  0,               VERB_BUILD
	qword OPT_SIGN_MACHO, 0,   str_o_sign_macho - opt_tbl, 0,               VERB_BUILD
	qword OPT_FUZZ_COV,   0,   str_o_fuzz_cov - opt_tbl,   0,               VERB_BUILD
	qword OPT_REMAP,     'r', str_o_remap - opt_tbl,     OF_VAL,          VB_REMAP
	qword OPT_CONTRACTS, 'c', str_o_contracts - opt_tbl, 0,               VB_ADV
	qword OPT_NO_SIMD,   0,   str_o_nosimd - opt_tbl,    0,               VB_ADV
	qword OPT_EXPLAIN,   'x', str_o_explain - opt_tbl,   0,               VB_ADV
	qword OPT_INTENT,    'i', str_o_intent - opt_tbl,    0,               VERB_ADVISE
	qword OPT_LINT,      0,   str_o_lint - opt_tbl,      0,               VB_ADV
	qword OPT_FMT,       0,   str_o_fmt - opt_tbl,       0,               VB_ADV
	qword OPT_PIN_SAFE,  0,   str_o_pin_safe - opt_tbl,  0,               VB_ADV
	qword OPT_NO_LINT,   0,   str_o_no_lint - opt_tbl,   0,               VB_ADV
	qword OPT_NO_FMT,    0,   str_o_no_fmt - opt_tbl,    0,               VB_ADV
	qword OPT_FIX,       0,   str_o_fix - opt_tbl,       0,               VERB_ADVISE
	qword OPT_UNSAFE,    0,   str_o_unsafe - opt_tbl,    0,               VERB_ADVISE
	qword OPT_DIFF,      0,   str_o_diff - opt_tbl,      0,               VERB_ADVISE | VERB_FIX | VERB_PROJECT | VERB_FMT
	qword OPT_ALL_FILES, 0,   str_o_all_files - opt_tbl, 0,               VERB_ADVISE
	qword OPT_CHECK_UNEMITTED, 0, str_o_check_unemit - opt_tbl, 0,        VB_ADV
	qword OPT_CONTRACT_STEPS, 0,  str_o_ct_steps - opt_tbl, OF_VAL,       VB_ADV
	qword OPT_FAILURES_ONLY, 0,   str_o_fail_only - opt_tbl, 0,           VB_ADV
	qword OPT_JSON,          0,   str_o_json - opt_tbl,     0,            VB_JSON
	qword OPT_MCP,           0,   str_o_mcp - opt_tbl,      0,            VERB_SERVE
	qword OPT_STD_PIN,       0,   str_o_std_pin - opt_tbl,  0,            VB_ADV
	qword OPT_FIX_CONTRACTS, 0,   str_o_fix_ct - opt_tbl,   0,            VERB_ADVISE | VERB_FIX | VERB_PROJECT
	qword OPT_ONLY,          0,   str_o_only - opt_tbl,     OF_VAL,       VB_ADV
	qword OPT_PIN,           0,   str_o_pin - opt_tbl,      OF_VAL,       VB_ADV
	qword OPT_BASE_DIR,      0,   str_o_base_dir - opt_tbl, OF_VAL,       VB_ASM
	qword OPT_SEARCH,        0,   str_o_search - opt_tbl,   OF_VAL,       VERB_API
	qword OPT_PREFIX,        0,   str_o_prefix - opt_tbl,   OF_VAL,       VERB_QUERY | VERB_EXPORT
	qword OPT_IN,            0,   str_o_in - opt_tbl,       OF_VAL,       VERB_SCAFFOLD
	qword OPT_OUT,           0,   str_o_out - opt_tbl,      OF_VAL,       VERB_SCAFFOLD
	qword OPT_SAVE,          0,   str_o_save - opt_tbl,     OF_VAL,       VERB_SCAFFOLD
	qword OPT_LOCALS,        0,   str_o_locals - opt_tbl,   OF_VAL,       VERB_SCAFFOLD
	qword OPT_HYDRO,         0,   str_o_hydro - opt_tbl,    OF_VAL,       VERB_SCAFFOLD
	qword OPT_FIELDS,        0,   str_o_fields - opt_tbl,   OF_VAL,       VERB_SCAFFOLD
	qword OPT_LAYOUT,        0,   str_o_layout - opt_tbl,   OF_VAL,       VERB_SCAFFOLD
	qword OPT_LAYER,         0,   str_o_layer - opt_tbl,    OF_VAL,       VERB_SCAFFOLD
	qword OPT_REGIONS,       0,   str_o_regions - opt_tbl,  OF_VAL,       VERB_SCAFFOLD
	qword OPT_HIDE,      'H', str_o_hide - opt_tbl,      OF_VAL,          VB_ADV
	qword OPT_FORMAT,    'f', str_o_format - opt_tbl,    OF_VAL,          VERB_DISASM
	qword OPT_BITS,      'b', str_o_bits - opt_tbl,      OF_VAL,          VERB_DISASM
	qword OPT_ORG,       'O', str_o_org - opt_tbl,       OF_VAL,          VERB_DISASM
	qword OPT_TOML,             0,   str_o_toml - opt_tbl,       0,               VB_TOML
	qword OPT_WRITE,            0,   str_o_write - opt_tbl,      0,               VERB_STD_MANIFEST | VERB_FIX | VERB_PROJECT | VERB_FMT
	qword OPT_CHK_MAN,          0,   str_o_check - opt_tbl,      0,               VERB_STD_MANIFEST
	qword OPT_KEY,              0,   str_o_key - opt_tbl,        OF_VAL,          VERB_SIGN
	qword OPT_TRUST,            0,   str_o_trust - opt_tbl,      OF_VAL,          VERB_SIGN
	qword OPT_PUBKEY,           0,   str_o_pubkey - opt_tbl,     OF_VAL,          VERB_VERIFY
	qword OPT_REQ_TRUST,        0,   str_o_req_trust - opt_tbl,  OF_VAL,          VERB_VERIFY
	qword OPT_DRY_RUN,          0,   str_o_dry_run - opt_tbl,    0,               VERB_UPDATE
	qword OPT_VERIFY_CONTRACTS, 0,   str_o_verify_ctr - opt_tbl, 0,               VERB_UPDATE
	qword OPT_ALLOW_MAJOR,      0,   str_o_allow_major - opt_tbl, 0,              VERB_UPDATE
	qword OPT_SOURCE_ROOT,      0,   str_o_source_root - opt_tbl, OF_VAL,         VB_SRCROOT
	qword OPT_OUT_DIR,          0,   str_o_out_dir - opt_tbl,    OF_VAL,          VERB_UPDATE
	qword OPT_KEEP_TMP,         0,   str_o_keep_tmp - opt_tbl,   0,               VERB_TEST
	qword OPT_FILTER,           0,   str_o_filter - opt_tbl,     OF_VAL,          VB_FILTER
	qword OPT_QEMU,             0,   str_o_qemu - opt_tbl,       OF_VAL,          VERB_TEST
	qword OPT_EQUIV,            0,   str_o_equiv - opt_tbl,      0,               VERB_PROVE | VERB_CHECK
	qword OPT_OPT_EQUIV,        0,   str_o_opt_equiv - opt_tbl,  OF_VAL,          VERB_PROVE | VERB_CHECK
	qword OPT_CHECK_MEM,        0,   str_o_check_mem - opt_tbl,  0,               VERB_PROVE | VERB_CHECK
	qword OPT_CHECK_ARITH,      0,   str_o_check_arith - opt_tbl, 0,              VERB_PROVE | VERB_CHECK
	qword OPT_CHECK_CT,         0,   str_o_check_ct - opt_tbl,   0,               VERB_PROVE | VERB_CHECK
	qword OPT_BMC,              0,   str_o_bmc - opt_tbl,        OF_VAL,          VERB_PROVE | VERB_CHECK
	qword OPT_EMIT_SMT,         0,   str_o_emit_smt - opt_tbl,   OF_VAL,          VERB_PROVE | VERB_CHECK
	qword OPT_SOLVER,           0,   str_o_solver - opt_tbl,     OF_VAL,          VERB_PROVE | VERB_CHECK | VERB_PLAN
	qword OPT_CROSS_CHECK,      0,   str_o_cross_check - opt_tbl, OF_VAL,         VERB_PROVE | VERB_CHECK
	qword OPT_EMIT_VAPOR,       0,   str_o_emit_vapor - opt_tbl, OF_VAL,          VERB_PROVE | VERB_CHECK
	qword OPT_SOLVER_BUDGET,    0,   str_o_solver_budget - opt_tbl, OF_VAL,       VERB_PROVE | VERB_CHECK
	qword OPT_TIMEOUT,          0,   str_o_timeout - opt_tbl,    OF_VAL,          VERB_PROVE | VERB_CHECK
	qword OPT_HEADER,           0,   str_o_header - opt_tbl,     OF_VAL,          VERB_EXPORT
	qword OPT_DEF,              0,   str_o_def - opt_tbl,        OF_VAL,          VERB_EXPORT
	qword OPT_EMIT_ASM,         0,   str_o_emit_asm - opt_tbl,   OF_VAL,          VERB_EXPORT
	qword OPT_FREESTANDING,     0,   str_o_freestanding - opt_tbl, 0,             VERB_EXPORT
	qword OPT_ALLOW_NON_C_ABI,  0,   str_o_allow_nonc - opt_tbl, 0,               VERB_EXPORT
	qword OPT_ALLOW_CONTRACT_VIOLATIONS, 0, str_o_allow_contract_violations - opt_tbl, 0, VERB_EXPORT
	qword OPT_NO_CACHE,         0,  str_o_no_cache - opt_tbl,         0,               VB_CACHE
	qword OPT_NO_IMAGE_CACHE,   0,  str_o_no_image_cache - opt_tbl,   0,               VB_CACHE
	qword OPT_CACHE_REPORT,     0,  str_o_cache_report - opt_tbl,     OF_VAL,          VB_CACHE
	qword OPT_CACHE_DIR,        0,  str_o_cache_dir - opt_tbl,        OF_VAL,          VB_CACHE
	qword OPT_JOBS,            'j', str_o_jobs - opt_tbl,             OF_VAL|OF_GLUED, VB_CACHE
	qword OPT_FORCE_ALL_PASSES, 0,  str_o_force_all_passes - opt_tbl, 0,               VB_PASSES
	qword OPT_NO_LEGACY_HYDRO_TEXT, 0, str_o_no_legacy_hydro_text - opt_tbl, 0,      VB_COMPILE
	qword 0, 0, 0, 0, 0

align 4
