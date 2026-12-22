"""Exercise the x64 alias diagnostics at both sides of the lowering boundary."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

compiler = os.environ.get('SAPPHIRE', './sapphire')
cases = [
    ('mov rcx, 1', 'q = m', 'reg'),
    ('div rcx', 'q = v', 'div'),
    ('mov rdx, 1;mov @q, @v', '', 'reg'),
    ('mov rax, 1;mov @m, @q', '', 'reg'),
    ('mov rcx, 1;add @m, 1', '', 'reg'),
    ('mov rcx, 1;mov @m, [@m]', '', 'reg'),
    ('mov @m, @v;add rcx, @m;mov @q, @m', '', 'reg'),
    ('mov rcx, [@m];mov @q, @m', '', 'reg'),
    ('mov rdi, 1', '', ''),
    ('mov rax, rsi // advise:ignore abi-unguarded-sysv-reg', '', ''),
    ('if_abi win64_x64;nop;else;nop;end;mov rax, rsi', '', 'sysv'),
    ('push rax;pop rcx;mov @q, @m', '', 'reg'),
    ('push rcx;mov rcx, 1;pop rcx;mov @q, @m', '', ''),
    ('mov rcx, 1;push rcx;pop rcx;mov @q, @m', '', 'reg'),
    ('mov rcx, 1', 'if m == 0 then;q = v;end', 'reg'),
    ('mov cl, 1;mov @q, @m', '', 'reg'),
    ('mov ch, 1;mov @q, @m', '', 'reg'),
    ('jmp .skip;mov rcx, 1;.skip:;mov @q, @m', '', ''),
    ('mov rcx, 1', 'invoke replace_value;q += m', ''),
    ('mov rcx, 1', 'invoke keep_value;q += m', 'reg'),
    ('rep movsb', 'q = m', 'reg'),
    ('mov rcx, 1;mov @m, 2;mov @q, @m', '', ''),
]
source = '''contract replace_value
	outputs abi.arg0
	stack_net 0
end
contract keep_value
	outputs none
	stack_net 0
end
region text
replace_value:
	mov rcx, 42
	ret
keep_value:
	ret
probe:
	do
		let m @ abi.arg0, v @ abi.arg1, q @ abi.ret0
		if_arch x86_64
			{native}
		elseif_arch aarch64
			nop
		end
		{portable}
		ret
	end
end
emit text
'''
rules = {'reg': 'abi-reg-clobber', 'div': 'abi-div-clobber', 'sysv': 'abi-unguarded-sysv-reg'}
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / 'alias.asm'
    failed = []
    for native, portable, expected in cases:
        path.write_text(source.format(native=native.replace(';', '\n\t\t\t'),
                                      portable=portable.replace(';', '\n\t\t')))
        output = subprocess.check_output([compiler, 'advise', '--target', 'win64_x64',
                                          '--lint', '--intent', path], text=True)
        found = re.findall(r'\[(abi-[\w-]+)\]', output)
        if found != ([rules[expected]] if expected else []):
            failed.append((native, portable, expected, found))
    assert not failed, failed
print(f'PASS: {len(cases)} native and portable alias flow cases')
