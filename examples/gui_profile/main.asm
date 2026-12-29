import "std/host_exe.asm" as host
import "app.hydro" as app

org host.ORG_BASE
if_abi win64
	emit host.header_gui(entry=host.gui_entry, text_end=host.gui_text_end, data_start=host.gui_data_start, data_end=host.gui_data_end, mem_end=host.gui_data_end + 4096, heap_reserve=0, heap_commit=0)
	emit host.start_gui(entry_fn=app.desktop)
else
	emit host.header_gui(entry=host.gui_entry, text_end=host.gui_text_end, data_start=host.gui_data_start, data_end=host.gui_data_end, mem_end=host.gui_data_end + 4096)
	emit host.start_main(entry_fn=app.desktop)
end
emit app.text
emit host.gui_data

region data
	qword 0x1337
end
emit data
emit host.gui_end

region bss, nobits, address=host.gui_data_end
scratch:
	reserve u8[4096]
end
