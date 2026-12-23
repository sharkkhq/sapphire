# Bifrost drivers

- Own native memory layout, texture descriptors, shader lowering, command encoding and transport here. Reuse `std/gpu` primitives. Never import Ergo.
- Keep freestanding layout code independent of OS runtimes. Share algorithms; specialize only genuine hardware differences.
- Implement the Core contract. Advertise only supported operations and reject unsupported combinations explicitly; never silently substitute simulation or lower quality.
- Check six-ABI import and pin safety. Compare layouts, bytes and errors with CPU/SIM, then exercise available hardware. Use VAPOR for fault paths and Defogger for emitted command and memory assertions.
