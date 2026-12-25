// std/bifrost/drivers/amd/tiling.asm — AMD Addrlib Tiling, DCC & Descriptor Contract Scaffold
// Consolidates std/bifrost/drivers/amd_layout.asm and GFX10.3/11/12 T#/S#/V# descriptor encoding.
//
// Planned silicon contracts:
//   - SW_4KB_S / SW_64KB_S / SW_256KB_Z / 3D / Array / MSAA FMASK/CMASK subresource layouts
//   - DCC metadata allocation & fast-clear register setup (GFX10/11) vs PTE-only DCC (GFX12)
//   - Native 32-byte T#, 16-byte S#, and 16-byte V# descriptor encoders

module_version 1, 0, 0
