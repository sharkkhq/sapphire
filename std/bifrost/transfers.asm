module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/amd_tiles.asm" as kernels

alias Pipelines = kernels.Pipelines
alias record = kernels.record

region text, align=16
	emit_once kernels.text
end

if_gpu amd_rdna2
	import "std/bifrost/drivers/amd_image.asm" as image
	region image_shader, align=256
		emit image.shader_code
	end
	region image_program, align=8
		emit image.program
	end
end

if_gpu amd
	region programs, align=8
		dword bt.ProgramKind.NATIVE, 0
		qword k_words - $, k_words.SIZE
		dword k_words.INSTRLEN, k_words.FULLREGS, k_words.CONSTVEC4S, k_words.BUF_CBASE, k_words.USER_CBASE, k_words.BRANCHSTACK
		dword k_words.LOCAL_X, k_words.LOCAL_Y, k_words.LOCAL_Z, k_words.NUM_BUFS
		dword bt.ProgramKind.NATIVE, 0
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
