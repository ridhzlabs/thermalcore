# ThermalCore

![ThermalCore banner](https://raw.githubusercontent.com/ridhzlabs/thermalcore/main/banner.jpg)

[![Release](https://img.shields.io/github/v/release/ridhzlabs/thermalcore?style=flat-square)](https://github.com/ridhzlabs/thermalcore/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/ridhzlabs/thermalcore/build.yml?branch=main&style=flat-square)](https://github.com/ridhzlabs/thermalcore/actions)
[![License](https://img.shields.io/github/license/ridhzlabs/thermalcore?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%2010%2B-3ddc84?style=flat-square)]()

**Universal thermal & power core for Android.** ThermalCore auto-detects your CPU clusters, GPU, thermal zones, storage and VM tunables, then applies safe, reversible profiles through a CLI, a live WebUI, or an AI thermal engine. No device-specific hardcoding, no framework, no kernel patches.

> Tested on a Redmi Note 14 Pro 5G (MediaTek MT6878) running a RealmeUI 7 port with KernelSU, but the module is built to work across Qualcomm, MediaTek, Exynos, Tensor and Unisoc platforms.

## Why ThermalCore

- **Universal by design.** CPU policies, GPU devfreq/KGSL nodes, thermal zones, schedulers and VM paths are discovered at runtime. Missing nodes are skipped, never forced.
- **Fast.** `status --json` went from **14.87s to ~0.42s** and hardware detection from **7.33s to ~0.38s** after replacing the fork-heavy hot paths with builtin shell reads. The WebUI refreshes almost instantly.
- **Safe.** Every apply takes an automatic snapshot first and rolls back on critical write failure. Uninstalling restores pre-install values.
- **Transparent.** Human-readable CLI, JSON output for automation, and a WebUI with live temps, frequencies, guard state and backups.

## Features

| Area | What it does |
| --- | --- |
| Auto-detection | CPU clusters, governors, available freqs, GPU node, thermal zones, storage, RAM, SoC and root manager |
| Profiles | `battery_saver`, `smartherm`, `balanced`, `performance`, `gaming`, plus a fully editable `custom` profile |
| Custom tuning | CPU/GPU frequency caps, governors, I/O scheduler and read-ahead, VM tunables, sugov rate limits |
| Thermal guard | Watches battery, skin and SoC sensors with hysteresis and a shared rate limit, caps CPU/GPU when a threshold is crossed, then restores the profile on cooldown |
| Audio safety | `gaming` protects FastMixer: ramped CPU caps, governor untouched, no compaction boost, one-shot underrun/overrun snapshot |
| Diagnostics | Read-only `modem` (network type/RAT/RSRP only, no operator/cell/IMEI) and `trace` (1–5 min CSV with audio footer) |
| Adaptive relief | Multitasking-safe memory relief under pressure plus a night lean mode — reversible kernel-cache trims only, never kills apps or drops the page cache |
| AI engine | Bundled `thermal-cored` daemon adapts to vendor thermal zones and learning props |
| WebUI | Live dashboard, one-tap profiles, guard controls, custom editor, backup/restore, log export |
| Conflict awareness | Passively reports other tuning/battery modules, including ones that lock cpufreq nodes. When a Frosty-style VM/IO tuner is active, ThermalCore skips those shared knobs (or forces them with `OVERRIDE_CONFLICTS=1`) |
| Safety net | Auto snapshot before apply, rollback on failure, factory restore on uninstall, managed-path-only writes |
| Updates | `updateJson` enabled, so the KernelSU/APatch manager can check and install new releases directly |

## Profiles

| Profile | CPU | GPU | I/O | VM | Use case |
| --- | --- | --- | --- | --- | --- |
| `battery_saver` | smart governor, gentle 75% cap | smart, 60% cap | lean read-ahead | lean writeback, no boost churn | long standby, low charge |
| `smartherm` | smart governor, cool 88% sustained cap | smart, 80% cap | lean read-ahead | zram-friendly swap, longer-lived caches, light compaction | cool + efficient daily driver, apps stay warm |
| `balanced` | smart governor, gentle 95% cap | smart, 90% cap | lean read-ahead | lean writeback, no watermark boost | daily driver |
| `performance` | full clocks, boost churn trimmed | performance governor | low latency | latency-friendly | heavy apps |
| `gaming` | sustained high caps, boost churn trimmed, audio-safe ramps | high caps + floor | low latency | responsiveness | long gaming sessions (MLBB) |
| `custom` | your values | your values | your values | your values | full control |

## Compatibility

- **Android:** 10+ (tested on Android 16), arm64.
- **Root managers:** KernelSU, APatch and MMRL for the full WebUI experience. Magisk can run the CLI/service side; its manager has no native webroot, so the WebUI is not available there.
- **SoCs:** runtime sysfs detection. Validated on MT6878 (MediaTek); generic fallbacks cover Qualcomm/Snapdragon (KGSL + devfreq), MediaTek Dimensity/Helio, Samsung Exynos, Google Tensor, Unisoc (Mali devfreq) and HiSilicon Kirin, plus legacy Mali/Xclipse nodes. The detected SoC vendor is shown in the WebUI.
- **ROMs:** the WebUI detects and displays HyperOS/MIUI, ColorOS/realme UI/OxygenOS, OriginOS/FuntouchOS, One UI, MagicOS, HiOS, XOS, EMUI and Flyme, and falls back to generic sysfs on AOSP-based ROMs. Battery nodes (`battery`, `bms`, `mtk-battery`, …) are probed instead of assumed.
- **Updates:** managers that read `updateJson` (KernelSU, APatch, MMRL) can update in place from the module page.

> Detection is best-effort: ThermalCore only writes to standard Linux sysfs nodes that exist on the device, and skips what the kernel does not expose. If your device behaves oddly, open an issue with the output of `thermalcore detect` and `thermalcore status --json`.

## Install

1. Download the latest `ThermalCore-<version>.zip` from [Releases](https://github.com/ridhzlabs/thermalcore/releases).
2. Open your root manager, go to **Modules**, choose **Install from storage**, and pick the zip.
3. Reboot.
4. Open the module in the manager and tap **WebUI** (KernelSU/APatch/MMRL).

Updating: use the manager's update button (powered by `update.json`), or flash a newer zip over the old one and reboot. Configuration and backups live in `/data/adb/thermal-core` and survive updates.

## Usage

```sh
thermalcore status                 # human-readable summary
thermalcore status --json          # machine-readable snapshot
thermalcore detect --refresh      # re-scan hardware
thermalcore profiles              # list profiles and mark the active one
thermalcore apply balanced        # snapshot + apply
thermalcore apply gaming --dry-run # print planned writes only
thermalcore custom set GPU_MAX_FREQ_PCT 70
thermalcore custom setmany CPU_GOVERNOR=schedutil VM_SWAPPINESS=60
thermalcore guard start|status|stop
thermalcore relief start|status|stop   # adaptive RAM relief + night lean watcher
thermalcore modem                 # read-only radio diagnostics (privacy-filtered)
thermalcore trace --minutes 1     # lightweight CSV + audio snapshot footer
thermalcore log export             # copy the log to /sdcard/Download/
thermalcore backup [name]         # manual snapshot
thermalcore backups               # list snapshots
thermalcore restore [name]        # restore latest or a named snapshot
thermalcore restore --factory     # pre-install values
thermalcore doctor                # self-test
```

All commands are available from the WebUI and as JSON for automation.

## Adaptive relief

A lightweight watcher (one tick every 30 s, single backlight + meminfo read) that reacts to memory pressure without ever hurting multitasking:

- **RAM relief** engages when `MemAvailable` drops to ≤ 15 % of total memory for two consecutive ticks while the screen is in use: it raises `vfs_cache_pressure` (reclaims dentry/inode caches only), lifts compaction proactiveness and the kswapd watermark boost. Nothing is killed, the page cache is never dropped, so open apps and their files stay warm.
- **Night lean** engages after ~10 minutes of screen-off inside the night window (default 01:00–06:00): leaner caches and compaction parked so the device spends less CPU while sleeping.
- Both revert to the active profile's VM baseline automatically — on wake, on recovery (`MemAvailable` ≥ low + 10 %), or when the feature is switched off. Disabling VM tuning turns both actions into no-ops.

Config keys: `ENABLE_RAM_RELIEF`, `NIGHT_LEAN`, `RAM_RELIEF_LOW_PCT` (5–50, default 15), `RAM_RELIEF_INTERVAL` (15–300 s, default 30), `NIGHT_START_HOUR` / `NIGHT_END_HOUR` (default 1 / 6).

## Guard, audio safety & coexistence

- **Thresholds:** `THERMAL_GUARD_SKIN_MAX_C` / `_RECOVER_C` (default 43/41), `THERMAL_GUARD_SOC_MAX_C` / `_RECOVER_C` (80/75), `THERMAL_GUARD_BATTERY_MAX_C` / `THERMAL_GUARD_RECOVER_C` (45/42), `THERMAL_GUARD_RATE_LIMIT_S` (60). The JSON status exposes the live values and a `reason`.
- **Ownership:** `THERMAL_OWNERSHIP=cooperative` (default) never raises a cap a vendor daemon lowered; `aggressive` forces the profile cap. Vendor trips are never written either way.
- **Audio safety:** `PROTECT_AUDIO=1` (default in `gaming`) ramps CPU max caps, leaves the governor alone, skips compaction boosts and records a one-shot FastMixer snapshot. Override per session with `THERMALCORE_PROTECT_AUDIO=1`.
- **Coexistence:** when a Frosty-style module owns VM/IO tuning, ThermalCore skips swappiness, scheduler and read-ahead writes with a note. `OVERRIDE_CONFLICTS=1` forces them; prefer disabling the duplicate module.
- **Diagnostics:** `thermalcore modem` is read-only and privacy-filtered; `thermalcore trace --minutes N` samples every 30 s with the screen off and 5 s with it on (override with `THERMALCORE_TRACE_IDLE_INTERVAL` / `THERMALCORE_TRACE_ACTIVE_INTERVAL`), then appends the audio snapshot.

## Performance

Measured on the test device (56 thermal zones, 2 CPU policies) before and after the 2.1.0 hot-path rewrite:

| Operation | 2.0.0 | 2.1.0 |
| --- | --- | --- |
| `status --json` | 14.87s | **0.42s** |
| `detect` | 7.33s | **0.38s** |
| `apply <profile>` | 3.6s | **1.2–2.0s** |
| `custom get all` | 0.11s | **0.06s** |

Root cause: this ROM's `/system/bin/sh` has no `printf` builtin, so every `printf` forked a ~17ms external process. Hot paths now use builtin `read`/`print`, in-process helpers, and fork-free zone/cluster/storage/GPU JSON emitters.

## Safety

- Only Linux-standard managed paths are touched (`cpufreq`, GPU devfreq/KGSL, VM sysctls, block queue). Vendor thermal trips are never written.
- A snapshot is taken before each apply; rollback triggers automatically on critical failure.
- Uninstall restores `install-initial` values and removes runtime data.
- The thermal guard caps frequencies and restores the previous profile after cooldown.
- Cooperative mode never raises a cap a vendor thermal daemon lowered; shared VM/IO knobs are skipped when a conflicting module is active. Radio diagnostics and tracing are read-only, and dbus/telephony data is filtered to network/RAT/signal fields only.

## Build

Requirements: Python 3 (stdlib only), Git.

```sh
python3 scripts/build_zip.py --out dist/ThermalCore-2.8.0.zip
```

The script packages exactly the module payload, sets executable modes, embeds the installer checksums and optionally overrides version metadata:

```sh
python3 scripts/build_zip.py --version 2.2.0 --version-code 4
```

## Tests

The offline mock suite builds a fake sysfs tree and exercises detection, profiles, guard, backup/restore, custom tuning and JSON output without touching the real kernel state:

```sh
su -c 'sh tests/mock_test.sh'
```

Expected: `228 passed, 0 failed`.

## CI/CD

- `Build` runs on every push/PR: shell and JS syntax checks, zip build, artifact upload.
- `Release` runs on `v*` tags: builds the versioned zip, extracts release notes from [CHANGELOG.md](CHANGELOG.md), publishes a GitHub release, then updates `update.json` so managers can update automatically.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release notes, or the [Releases](https://github.com/ridhzlabs/thermalcore/releases) page.

## License

Apache License 2.0. See [LICENSE](LICENSE).

## Credits

Built and maintained by [ridhzxlabs](https://github.com/ridhzlabs). Thanks to the KernelSU, APatch and MMRL projects for the module and WebUI infrastructure.
