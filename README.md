# sysinfo-backend-windows

Windows backend for [sysinfo-protocol](https://github.com/egao1980/sysinfo-protocol):
CPU, memory, disks, network and processes through kernel32, ntdll, psapi and
iphlpapi. System DLLs only, so there is nothing native to install.

```lisp
(asdf:load-system "sysinfo-backend-windows")   ; on Windows sets *sysinfo-backend*
(sysinfo-protocol:virtual-memory)
(sysinfo-protocol:process-info nil)
```

- Loads on every OS; supports nothing off Windows.
- `load-average` signals `unsupported-metric`: Windows has none.
- Tests run the protocol suite and compare with psutil on the same machine (`uv run --with psutil`; skipped without uv).

Alpha quality. MIT.
