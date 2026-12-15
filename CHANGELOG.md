# Changelog

## [v2.8.0] - 2026-12-16

### Multi-sensor guard, audio safety, coexistence & diagnostics
- Thermal guard now watches three sensors — battery (45 °C), skin/`ap_ntc` (43 °C) and SoC (80 °C) — with per-sensor hysteresis (skin −2 °C, SoC −5 °C, battery −3 °C), a shared action rate limit (60 s) and a reason string in `guard.state`/`status --json`. `THERMAL_OWNERSHIP=cooperative` (default) respects vendor thermal caps and never raises a cap a vendor daemon lowered; `aggressive` forces profile caps.
- Audio safety for long MLBB sessions: `gaming` ships `PROTECT_AUDIO=1`. While enabled, CPU caps are ramped in steps, the governor is left untouched, compaction boosts are skipped, and a one-shot FastMixer snapshot (`underruns`/`overruns`/jitter) is recorded at apply/trace end. No polling daemon.
- Module coexistence: conflict detection now maps each detected module to thermal/CPU/VM/IO domains. Frosty-style VM/IO tuners make ThermalCore skip swappiness, scheduler and read-ahead writes with an explicit note; set `OVERRIDE_CONFLICTS=1` to force them.
- Diagnostics: `thermalcore modem` prints only network type, data state, RAT, NR state and RSRP/RSRQ (operator, cell ID, IMEI and phone number are filtered out) and is read-only. `thermalcore trace --minutes 1..5` writes a lightweight CSV with adaptive 5 s/30 s on/off-screen sampling and an audio-snapshot footer.
- `thermalcore apply <profile> --dry-run` and a WebUI **Dry run** button print planned writes without touching anything.
- WebUI: Guard sensors and Audio safety cards, skin/SoC sliders, rate-limit and ownership selects, custom `PROTECT_AUDIO`, and read-only radio/trace diagnostic buttons.
- Tests: mock suite extended to 228 checks (conflict skips/override, audio snapshot, audio-safe apply, modem privacy, trace, status JSON fields, dry-run).

### Notes
- Update in place or flash over 2.7.0, then reboot once. Defaults are conservative; validate MLBB 30 min from cool and idle drain after updating. Uninstall still restores install-initial values.

## [v2.7.0] - 2026-12-06

### Broader device & ROM support
- SoC vendor detection (Qualcomm/Snapdragon, MediaTek, Samsung Exynos, Google Tensor, Unisoc, HiSilicon Kirin) shown in the WebUI device card and status JSON, with platform/hardware heuristics as fallback.
- ROM detection and display: HyperOS/MIUI, ColorOS/realme UI/OxygenOS, OriginOS/FuntouchOS, One UI, MagicOS, HiOS, XOS, EMUI and Flyme.
- Battery supply node is probed (`battery`, `bms`, `battery0`, `mtk-battery`, `qcom-battery`, …) instead of assuming `battery`.
- GPU devfreq detection also recognises `bifrost`/`valhall` Mali nodes; README compatibility section updated.

### Notes
- Detection only: ThermalCore still writes exclusively to standard sysfs nodes that exist on the device. Update in place or flash over 2.6.0, then reboot once.

## [v2.6.0] - 2026-12-06

### WebUI redesign: Material 3 Expressive (HMA-OSS / LSPosed style)
- Rebuilt the KernelSU/APatch/MMRL WebUI theme after the Material 3 Expressive (Android 16) language used by HMA-OSS and LSPosed: tonal surfaces, vibrant accents, larger expressive shapes (30dp cards, 28dp dialogs, pill controls), shape-morph on press, springy motion, emphasized typography. All controls, JS hooks and content are unchanged.
- Full light + dark schemes now follow the system (`prefers-color-scheme`, Material You style) instead of forcing dark; `data-theme` still allows manual override. Safe-area insets, reduced-motion and high-contrast support retained.
- No module behaviour changes; kernel logic untouched. Pure presentation-layer restyle of `webroot/`.

### Notes
- Update in place or flash over 2.5.2, then reboot once.

## [v2.5.2] - 2026-11-22

### Conflict handling
- Conflict detection now also flags battery/RAM optimiser modules (e.g. ones that freeze GMS, tune LMK or `chmod 444` the cpufreq nodes), not only thermal/governor tuners.
- `apply` now pre-flights the CPU frequency nodes: if another module made them read-only, it aborts with an explicit explanation instead of a confusing partial apply + rollback. No changes are written in that case.
- Note: if a battery module locks cpufreq or resets `vfs_cache_pressure`, disable it — two modules writing the same knobs can never both win.

### Notes
- Update in place or flash over 2.5.1, then reboot once.

## [v2.5.1] - 2026-11-16

### SmartTherm: multitasking-first memory policy
- `smartherm` now pins swappiness to the stock 100 baseline (instead of leaving a previous profile's low value in place), so zram compresses background apps instead of the low-memory killer ejecting them — switching apps no longer forces a cold start.
- Cache pressure eased from 60 to 50: app binaries and resources stay in the page cache, so reopened apps resume warm.
- CPU/GPU caps are unchanged (88% / 80%), so the cool-and-lean behaviour stays the same.
- Note: OEM background-app restrictions can still kill apps; this profile only removes ThermalCore's own contribution to cold starts.

### Notes
- Update in place or flash over 2.5.0, then reboot once.

## [v2.5.0] - 2026-11-16

### New profile: SmartTherm
- `smartherm` targets the sweet spot the other profiles miss: cool, battery-lean and still fast. Vendor smart governors and their fast ramping are kept, only the sustained peak clocks are trimmed (88% CPU / 80% GPU), background compaction is lightened, watermark boost churn is off and file caches live longer so apps reload less.
- Plus in the CLI (`thermalcore apply smartherm`), the WebUI profile grid (icy-blue card) and the status/description badge.
- Restore, guard recovery and JSON status all understand the new profile.

### Notes
- Update in place or flash over 2.4.0, then reboot once.

## [v2.4.0] - 2026-11-15

### Adaptive relief (multitasking-safe)
- New `relief` watcher: reacts to real memory pressure with reversible kernel-cache trims (higher vfs cache pressure, more proactive compaction, temporary watermark boost) instead of dropping caches or killing apps, so background apps and open files stay warm.
- New night lean mode: after ~10 minutes of screen-off inside the night window the watcher parks background compaction and keeps caches lean, cutting idle CPU; it reverts automatically at wake.
- Everything reverses to the active profile's VM baseline on recovery or when disabled, and both actions respect the VM tuning switch.

### Awareness & tooling
- Passive conflict detection: other tuning/thermal modules are listed in the status JSON and shown as a WebUI warning on the Advanced tab; ThermalCore never writes to them.
- New `thermalcore relief start|stop|status` CLI.
- Log export: one tap in the WebUI (or `thermalcore log export`) writes the log to `/sdcard/Download/`.
- New config keys: `ENABLE_RAM_RELIEF`, `NIGHT_LEAN`, `RAM_RELIEF_LOW_PCT`, `RAM_RELIEF_INTERVAL`, `NIGHT_START_HOUR`, `NIGHT_END_HOUR`.

### Notes
- Update in place from the manager or flash over 2.3.3, then reboot once.

## [v2.3.3] - 2026-11-14

### Navigation bar hardening
- The sliding tab indicator is now driven purely by CSS (one transform per tab index, fixed cell width): no measuring, no resize handling and no width animation, so it can no longer misplace, stretch or escape the bar while switching tabs or during viewport changes.
- Tabs now use equal-width cells so the indicator stays perfectly aligned on any screen width.
- Safe-area offsets for the navigation bar, page padding and toasts now fall back to plain pixel values if the WebView does not support safe-area insets, keeping every fixed element pinned to the correct spot.

### Notes
- Update in place from the manager or flash over 2.3.2, then reboot once.

## [v2.3.2] - 2026-11-14

### Floating navigation bar
- The navigation bar now floats detached from the screen edge as a centered pill (solid tonal surface, no blur) in the iOS-style floating position while staying Material 3.
- Fixed the buggy tab indicator: it is now a single JS-positioned pill that slides smoothly between tabs (transform/opacity only), with instant placement on load and resize.

### Automatic releases
- Every push to main now creates or updates the GitHub release for the current module.prop version automatically (asset, notes and update.json manifest), so shipping a change needs nothing more than a commit.

### Notes
- Update in place from the manager or flash over 2.3.1, then reboot once.

## [v2.3.1] - 2026-11-14

### Material You refinements
- Cards are now borderless elevated surfaces with the signature 30dp corner radius; dialogs use 24dp.
- Top app bar blends into the background like native Material You apps; the navigation bar sits on the base surface.
- Section labels follow the Android Settings group style (primary-coloured group titles).
- Settings rows are full M3 list rows: leading icon in a tonal circle, no divider lines, 56dp minimum height.

### Notes
- Update in place from the manager or flash over 2.3.0, then reboot once.

## [v2.3.0] - 2026-11-14

### Material You WebUI
- Full Material 3 redesign: tonal surface palette (warm-orange seed), 24px rounded cards, pill navigation bar with animated indicator, M3 switches and sliders (vertical-bar handle), pill buttons and snackbar-style toasts.
- Profile-aware dynamic tint: the dashboard hero and profile cards adopt the color of the active profile (green battery saver, orange performance, red gaming...).
- Smoother and lighter at the same time: backdrop blur removed everywhere, all motion is transform/opacity only, subtle ripple feedback, reduced-motion respected.

### Notes
- Update in place from the manager or flash over 2.2.1, then reboot once.

## [v2.2.1] - 2026-11-13

### Dynamic module description badge
- The root manager (KernelSU / APatch / MMRL) now shows the **active profile** in the module description with an emoji badge: ✅ Balanced, 🔋 Battery Saver, 🚀 Performance, 🎮 Gaming, 🛠️ Custom - plus clock caps and daemon state.
- The badge updates automatically on every profile apply (manual, WebUI, post-boot restore and thermal-guard recovery) - no reboot needed, just refresh the module page.

### Notes
- Update in place from the manager or flash over 2.2.0, then reboot once.

## [v2.2.0] - 2026-11-09

### Battery efficiency pass
- `battery_saver`: vendor smart governors kept (no more `powersave` stutter), caps eased to 75% CPU / 60% GPU, 256 KB read-ahead, proactive compaction off and watermark boost disabled - endurance without lag or extra heat.
- `balanced`: gentle 95% CPU / 90% GPU caps, 256 KB read-ahead, lean writeback (dirty 20/5, vfs pressure 80) and watermark boost disabled - full-speed feel, lower drain.
- `performance` / `gaming`: full clocks, floors and low-latency I/O unchanged; only watermark boost churn is disabled, which trims background power for free.
- New tunable `VM_WATERMARK_BOOST_FACTOR` (0-1000000, -1 = keep) in `custom.conf` and the WebUI custom tab.
- Notifications, Doze, sync and wakelock behaviour are untouched - all changes are kernel sysfs only, so nothing heats up beyond normal caps.

### Notes
- Update in place from the manager or flash over 2.1.1, then reboot.

## [v2.1.1] - 2026-11-09

### Fixes
- WebUI bridge compatibility with KernelSU, KernelSU-Next, APatch and MMRL: async `exec` now receives a global callback name instead of a function object. This is the root cause of the false "Apply failed — rolled back / command timed out" dialog after ~25 seconds.
- Apply, backup, restore, custom profile and config actions receive their real exit code, stdout and stderr again instead of waiting forever for a callback that never ran.
- Separate timeout budgets: actions get 60s, status and log polling 30s. A real timeout is reported as a timeout and no longer claims the module rolled back.
- The WebUI recovers live telemetry instead of silently staying on demo values when the bridge is slow.

### Notes
- No kernel or thermal behaviour changed from 2.1.0; this is a WebUI reliability hotfix.
- Update in place from the manager or flash over 2.1.0, then reboot.

## [v2.1.0] - 2026-11-08

### Highlights
- Universal detection hardened for third-party ROMs and spoofed fingerprints: chipset/platform are read from real props and sysfs, not the build fingerprint.
- New module banner and description; version bumped to 2.1.0 (versionCode 3).
- Manager updates enabled through `updateJson`.

### Performance
- `status --json` reduced from 14.87s to ~0.42s and `detect` from 7.33s to ~0.38s.
- Profile apply reduced from ~3.6s to ~1.2–2.0s.
- Fork-free thermal zone, cluster, storage, GPU and VM JSON emitters; builtin reads and in-process config parsing replace per-value subprocesses.
- Root cause: this ROM's shell has no `printf` builtin, so every `printf` was a ~17ms external fork.

### Fixes
- 32-bit shell arithmetic overflow in percentage-based frequency math.
- Global variable clobbering in VM tuning and `custom setmany` argument handling.
- Scheduler parsing fallback when the selected value is not bracketed.
- Backup manifests now store and restore the active profile.
- Cleanup hook renamed so glob-based `service.d` runners execute it.

### Notes
- Flash over 2.0.0 and reboot. Runtime data in `/data/adb/thermal-core` is preserved.
- WebUI requires KernelSU, APatch or MMRL.

## [v2.0.0] - 2026-11-06

- First public release.
- Universal hardware detection: CPU clusters, GPU, thermal zones, storage, VM, SoC and root manager.
- Five profiles: battery saver, balanced, performance, gaming and custom.
- CLI with human-readable and JSON output.
- Live WebUI with dashboard, profile switching, guard controls and custom editor.
- Thermal guard with trigger, mitigation and cooldown recovery.
- Snapshot, restore and factory-restore safety model with automatic rollback.
- Bundled AI thermal engine daemon.
- Install, uninstall, boot and cleanup lifecycle scripts.
- 70-case offline mock test suite.
