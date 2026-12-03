// tests/defogger/fixtures/provenance/obj_mod.asm — ELF64 relocatable object fixture
bits 64

export obj_entry, function
extern ext_helper

region text, alloc, exec, align=16
obj_entry:
    call ext_helper
    ret
end

region rodata, alloc, align=8
tag: byte "OBJ", 0
end

region bss, alloc, write, nobits, align=16
bss_buf: reserve u8[64]
end
