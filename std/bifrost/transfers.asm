module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/amd_tiles.asm" as kernels

alias Pipelines = kernels.Pipelines
alias record = kernels.record

region text, align=16
	emit_once kernels.text
end

if_gpu amd
	if_gpu amd_rdna3
		_image_isa = bt.ISA_AMD_RDNA3
	else
		_image_isa = bt.ISA_AMD_RDNA2
	end
	region image_shader, align=256
	k_store_words: emit kernels.store_words as gpu.target
	align 256
	k_store_vectors: emit kernels.store_vectors as gpu.target
	end
	region image_program, align=8
		dword bt.ProgramKind.NATIVE, _image_isa
		qword k_store_words - $, k_store_words.SIZE
		dword k_store_words.INSTRLEN, k_store_words.FULLREGS, k_store_words.CONSTVEC4S, k_store_words.BUF_CBASE, k_store_words.USER_CBASE, k_store_words.BRANCHSTACK
		dword k_store_words.LOCAL_X, k_store_words.LOCAL_Y, k_store_words.LOCAL_Z, k_store_words.NUM_BUFS
		dword bt.ProgramKind.NATIVE, _image_isa
		qword k_store_vectors - $, k_store_vectors.SIZE
		dword k_store_vectors.INSTRLEN, k_store_vectors.FULLREGS, k_store_vectors.CONSTVEC4S, k_store_vectors.BUF_CBASE, k_store_vectors.USER_CBASE, k_store_vectors.BRANCHSTACK
		dword k_store_vectors.LOCAL_X, k_store_vectors.LOCAL_Y, k_store_vectors.LOCAL_Z, k_store_vectors.NUM_BUFS
	end
	region programs, align=8
		dword bt.ProgramKind.NATIVE, _image_isa
		qword k_words - $, k_words.SIZE
		dword k_words.INSTRLEN, k_words.FULLREGS, k_words.CONSTVEC4S, k_words.BUF_CBASE, k_words.USER_CBASE, k_words.BRANCHSTACK
		dword k_words.LOCAL_X, k_words.LOCAL_Y, k_words.LOCAL_Z, k_words.NUM_BUFS
		dword bt.ProgramKind.NATIVE, _image_isa
		qword k_vectors - $, k_vectors.SIZE
		dword k_vectors.INSTRLEN, k_vectors.FULLREGS, k_vectors.CONSTVEC4S, k_vectors.BUF_CBASE, k_vectors.USER_CBASE, k_vectors.BRANCHSTACK
		dword k_vectors.LOCAL_X, k_vectors.LOCAL_Y, k_vectors.LOCAL_Z, k_vectors.NUM_BUFS
	end

	region shaders, align=256
	k_words: emit kernels.tile_words as gpu.target
	align 256
	k_vectors: emit kernels.tile_vectors as gpu.target
	end
end
