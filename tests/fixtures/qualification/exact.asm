region affine
do
	let value @ abi.arg0
	let delta @ abi.arg1
	let result @ abi.ret0
	value += delta
	result := value
	result += 7
	ret
end
end
emit affine
