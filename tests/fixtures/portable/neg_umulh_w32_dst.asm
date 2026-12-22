f:
	do
		let x @ abi.arg0, a @ abi.arg1, b @ abi.arg2
		x:32 = umulh(a, b)
		ret
	end
