# sysinfo-backend-windows

Windows backend for [sysinfo-protocol](https://github.com/egao1980/sysinfo-protocol):
CPU, memory, disks, network and processes through kernel32 (with the psapi
calls it exports), ntdll, iphlpapi, advapi32, shell32 and powrprof. System
DLLs only, so there is nothing native to install. 64-bit Windows.

```lisp
(asdf:load-system "sysinfo-backend-windows")   ; on Windows sets *sysinfo-backend*
(sysinfo-protocol:virtual-memory)
(sysinfo-protocol:process-info nil)
```

- Loads on every OS; supports nothing off Windows.
- Semantics follow psutil on Windows.

Reported:

- `cpu-count` (logical over all processor groups; physical cores, or NIL), `cpu-times` and `per-cpu-times` (user, system, idle, irq), `cpu-frequency` (current and max MHz; min is 0).
- `virtual-memory`: total, available, used, free, percent.
- `swap-memory`: total, used, free, percent (commit limit minus physical memory, scaled by page file use).
- `disk-partitions` (drive letters; options `rw`/`ro` and the drive type), `disk-usage`.
- `net-io-counters`: one per adapter, named as Windows shows it.
- `boot-time`, `pids`, `process-info`, `process-cmdline`.

Not reported:

- `load-average` signals `unsupported-metric`: Windows has none.
- `cpu-frequency` signals `unsupported-metric` when the OS gives no figure (some VMs).
- CPU `nice`, `iowait` and the other Linux fields are NIL.
- Memory `active`, `inactive`, `wired`, `buffers`, `cached`, `shared`, `slab` are NIL.
- Swap `sin` / `sout` are NIL.
- Process `uid` is NIL (`username` is `DOMAIN\user`); `status` is always `:running`; `nice` is the priority class number.
- A process Windows will not open (pid 0, pid 4, protected services) has only pid, ppid, name and thread count; the rest is NIL.
- Folder mount points, and the `compressed` / `readonly` options psutil adds.
- Per-CPU times cover one processor group (up to 64 CPUs), as in psutil.

Tests run the protocol suite and compare with psutil on the same machine (`uv run --with psutil`; skipped without uv). Off Windows only the pure helpers are tested.

Alpha quality. MIT.
