// std/abi/version.asm — Layer 0: Semantic Version ABI Layout & Constants
// Targets: all 6 profiles (sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, darwin_a64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).

module_version 1, 0, 0

SEMVER_PRE_NONE = 0

struct SemVer, layout=c
	major: u16
	minor: u16
	patch: u16
	pre: u16
end
assert SemVer.SIZE == 8
assert SemVer.major == 0
assert SemVer.minor == 2
assert SemVer.patch == 4
assert SemVer.pre == 6
