// std/bifrost/drivers/mali/csf.asm — ARM Mali CSF (Command Stream Frontend) Contract Scaffold
//
// Planned silicon contracts:
//   - CSF 64-bit command ring encoding (RUN_IDVS, RUN_COMPUTE, RUN_FRAGMENT, SYNC_ADD64/WAIT64)
//   - Tiler heap & polygon list buffer allocation for TBDR fragment passes
//   - Panthor DRM group/queue submission & syncobj timeline integration

module_version 1, 0, 0
