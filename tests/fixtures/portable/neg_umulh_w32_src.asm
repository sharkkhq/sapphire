f:
	do
		let x @ abi.arg0, a @ abi.arg1, b @ abi.arg2
		x = umulh(a:32, b)
		ret
	end
