// Relocatable function-level fragment cache, dependency/override validation,
// and incremental telemetry reporting (shared between fresh builds and serve).
include once "src/state.asm" as st

// Record a negative-probe target-override path (deduplicated in ST_NEG_PROBES).
contract record_neg_probe
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Compute separate iface_hash[32], impl_hash[32], proof_hash[32], frag_key[32]
// for a Hydro function node (arg0=DirectCtx*, arg1=fn_node_idx, arg2=FragCapture*).
// Returns 1 on success, 0 if function is not fragment-cacheable.
contract compute_fn_identities
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Load & validate a cached relocatable fragment before lowering/encoding.
// arg0=FragCapture* (with frag_key populated). Returns LoadedFrag* or 0 on miss.
contract try_load_frag
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Atomically store a validated relocatable fragment (arg0=FragCapture*, arg1=LoadedFrag*).
// Returns 1 on publish, 0 on skip/failure.
contract store_frag
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Record an incremental per-function event into ST_CACHE_FN_LOG.
// arg0=sym_name, arg1=mod_idx, arg2=CFN_ACT_*, arg3=reason_cstr
contract record_fn_event
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Emit observed incremental cache report JSON (to ST_CACHE_REPORT_PATH or stderr).
contract emit_cache_report
	inputs state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Capture current compilation's dependency + negative-probe blob for shared
// invalidation between fresh builds and warm `serve` sessions.
// arg0=root_path -> ret0=blob_ptr (0 on failure), ret1=blob_len
contract capture_dep_blob
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Validate a dependency + negative-probe blob (arg0=blob_ptr, arg1=blob_len).
// Returns 1 if all deps match digests and all negative probes remain absent, 0 otherwise.
contract validate_dep_blob
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
record_neg_probe:
	do
		ret
	end

align 4
compute_fn_identities:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
try_load_frag:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
store_frag:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
record_fn_event:
	do
		ret
	end

align 4
emit_cache_report:
	do
		ret
	end

align 4
capture_dep_blob:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end

align 4
validate_dep_blob:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
