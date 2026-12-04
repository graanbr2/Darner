# 1440p testing on an RTX 12 GB card

In F1, apply **PRESETS → RTX 12 GB (1440P)**. It selects Series S, 2560×1440
output, DLSS Quality, and Medium textures. Start with ray tracing and frame
generation off. Once the route is stable, the two FG cases measure what
changes when DLSS FG 2× is enabled.

The vendor defaults for small-texture placement come from Darner
`v2026.12.03.02`. `DARNER_TEX_PARK_ADAPTIVE=1` enables a separate experiment.
It limits new local texture-pool blocks when the DXGI budget has 512 MiB
or less free. Growth can resume after three seconds with at least 896 MiB
free. Shared texture-pool growth leaves at least 2 GiB of available physical
RAM, then waits for 512 MiB of sustained recovery. Existing shared-memory,
commit, buffer, and frame-generation limits still apply. The setting
controls pool growth. Other allocations can still reduce memory headroom.

## Run the matrix on Windows

Build this branch and `v2026.12.03.02` in separate checkouts with the same
toolchain. Use `v2026.12.03.01` as the control only when you want to compare
directly with that older release. In both cases build with diagnostics.

```powershell
cargo build --locked --profile diag -p darner --features diagnostics
```

```powershell
.\scripts\bench-1440p.ps1 -PlanOnly
.\scripts\bench-1440p.ps1 -BaselineDarner $baselineExe -CandidateDarner $candidateExe `
  -Exe $titleExe -Seed $saveBackup -Route $routeFile -Out $newOutputFolder
```

Use a save at the starting point of a representative stress route. The
suite clones the save for each run, warms the performance configurations,
and gives each binary its own settings and caches. It uses an installed
NVIDIA SDK. Pass `-StreamlineDir` if you installed it to a custom location.
The report records each binary's SHA-256.

The cases isolate the build, small-texture placement, console profile,
texture quality, adaptive pool and FG 2×. `-Case` selects cases for targeted
retests. The two `hang-*` cases enable light DRED with RT off and vary FG.
You can pass `-HangSeed` and `-HangRoute` for a repeatable hang. Keep the
DRED runs out of the performance comparison. `-IncludeHardwareRT` adds a
hardware RT case with FG off and a baseline/candidate pair with Series X,
High textures, DLSS Quality at 1440p and DLSS FG 2×. The `soak-s` case
measures 30 minutes.

Compare p95/p99 rendered frame times, hitches per minute, held texture
slots, and process-scoped DXGI local and shared memory. Review `device_errors`
and check texture arrivals and visual quality in the same scene.

## Check the hardware RT changes

Use the previous `perf/rtx5070-12gb` build as the baseline to isolate the
retirement queue and BLAS/TLAS changes. Run the RT pair with settings that
match the original report.

```powershell
.\scripts\bench-1440p.ps1 -IncludeHardwareRT `
  -Case release-rt-x-2x,candidate-rt-x-2x `
  -BaselineDarner $baselineExe -CandidateDarner $candidateExe `
  -Exe $titleExe -Seed $saveBackup -Route $routeFile -Out $newOutputFolder
```

Compare the hitches on entry separately from the steady-state runs. Watch the
`hardware RT budget` line for queued builds and work sent past the budget.
While streaming, check how long reflections or shadows take to settle with
the smaller BLAS batches. Set `-Repeat 1 -Seconds 1800` for a 30-minute run
per build to compare memory and stability under prolonged load.

The runtime fixes leave the shader translator, cache keys and host pipeline
library format intact. For an in-place gameplay upgrade on the same GPU and
driver, keep the existing Darner cache and use the same graphics settings.
The benchmark opens separate caches for the two builds and warms each one.

## Count the displayed frames

Capture a PresentMon 2.x CSV with display tracking of the Darner process
for the same measurement window. Use the main swap chain if several are
present. PresentMon frame-type labels depend on the capture and driver.

```powershell
.\scripts\compare-presentmon.ps1 -Csv $presentMonCsv -Run $runDirectory
```

Streamline's shown-frame count includes the rendered frames while FG is
active. The report gives the generated frames separately. Dropped frames
and differences in capture windows can change the PresentMon totals.
