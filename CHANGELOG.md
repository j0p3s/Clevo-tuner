# Changelog

All notable changes to ClevoTune. Versions follow [Semantic Versioning](https://semver.org/).

## v1.8.2
- **Fan control fixes** from a review of the fan code (the updater is unchanged):
  - If handing a fan back to the EC failed (after repeated EC errors, or on exit/sleep/watchdog), ClevoTune used to mark the fan as returned anyway. It now keeps it marked as forced and retries every tick until the EC answers.
  - **Hot minimum duty:** from 80 °C (hottest of CPU/GPU) no fan in Curve or Fixed mode stays below 40%. A curve point or fixed value of 0% used to leave a hot machine nearly without airflow. The 92 °C safety (100%) is unchanged.
  - **Stalled fan warning:** a fan that reads 0 RPM for 10 s while the EC drives it at 30% or more is reported in the log once. Nothing else changes.
  - The fan RPM read re-checks its high byte, so a reading taken while the EC updates it no longer shows a wrong RPM.
  - Fan timers (3 s duty refresh, 30 s EC hold) use a monotonic clock, so changing the system time cannot stall them.
  - tests/runtime.ps1 now runs the fan control against a fake EC.

## v1.8.1
- **Updater hardening** (found in a security audit of the self-updater, no change to fan control):
  - A release without a SHA-256 checksum is now refused. Before, the update installed anyway and only logged a note.
  - The download address must be an official `github.com/j0p3s/Clevo-tuner/releases/download/` link.
  - The downloaded file is checked against its checksum again right before it replaces the program file, so a file swapped while ClevoTune was closing is not installed. On a mismatch the previous version restarts.

## v1.8.0
- **Auto updater** in Settings → ClevoTune updates. It checks this project's GitHub releases, shows the installed and the latest version, and installs an update with one click: the download is checked against the release's SHA-256 checksum, size and file type, the new version replaces the current file (a versioned file name such as `ClevoTune.v1.8.0.exe` is renamed to the new version), and ClevoTune restarts in the same mode (window or tray). If the file cannot be replaced, the previous version restarts instead. During the restart the fans run on the EC for a few seconds.
- **Check for updates on launch** (tick box, on by default): checks shortly after start and every 12 hours while running, and shows a tray notification once per new version.
- **Install updates automatically** (tick box, off by default): installs a new version as soon as the check finds it.
- Release notes button opens the release page.

## v1.7.2
Fan safety hardening after a multi-model code review (no new features, no change to your curves or profiles).
- **Fan watchdog:** if fan control stops for 15 s while a fan is forced (frozen window, stuck operation), the fans are handed back to the EC so its own thermal table takes over. Control resumes on its own when the loop runs again.
- **Sleep and exit:** fans are returned to the EC right before the laptop suspends and when the process exits, and control resumes after wake. CPU power no longer shows a spike after resume.
- **A failing sensor no longer pauses fan control.** Previously an error in a CPU, GPU or EC reading skipped the whole control step, leaving the fans at their last duty. Each reading is now isolated.
- **No stale EC temperatures:** when an EC read fails, its temperature is cleared instead of reusing the last value, so the safety check and the fallbacks never act on old data.
- **Repeated EC write errors:** after 3 errors in a row, that fan goes back to EC auto for 30 s instead of staying stuck at a duty that can no longer be updated. The 100 % safety mode still wins.
- **Safety mode hysteresis:** after reaching the safety temperature (default 92 °C), fans stay at 100 % until the temperature drops 5 °C below it, instead of flapping at the threshold.
- Returning the fans to the EC now retries up to 5 times and logs a warning if a fan does not confirm. If the timer loop keeps failing, the fans are returned to the EC.
- Fan status texts are now in English and translated (some were hard-coded in Portuguese).

## v1.7.1
- Profiles and fan curves are now saved safely: settings are written to a temporary file and swapped in, keeping the previous version as `config.json.bak`. If `config.json` is ever unreadable (for example after a power loss or reboot during a save), ClevoTune restores the backup instead of silently starting with empty settings and overwriting your profiles. The broken file is kept as `config.json.corrupt`.
- Settings → mVolt+: **Disable mVolt+ startup task**. mVolt+ can register its own logon task (`--apply-startup-profile`) that shows "No startup profile is configured for this BIOS" at every sign-in. The button lists such tasks, asks for confirmation and disables them. ClevoTune's own task is never touched, and the mVolt+ task can be re-enabled in Task Scheduler.

## v1.7.0
- Saving a profile now also stores the fan curves (mode, source, fixed % and points of both fans). Loading a profile, applying it from the tray, and the on-open/startup profile restore its curves too. Older profiles without curves keep the current ones.
- Tray right-click menu: **Load CPU curve from profile** and **Load GPU curve from profile**.

## v1.6.6
- Harden Windows Task Scheduler startup: elevated interactive logon, 15-second delay, battery support, unlimited runtime and missed-start recovery.
- Safely encode CMD launch paths and set the working directory for both launchers.
- Report task creation/removal failures and refresh enabled startup tasks when opening a new app version.

## [1.6.5] - 2026-11-07
### Fixed
- Slow mVolt+ commands and update downloads keep the UI dispatcher, sensor polling and fan-control timer running. Concurrent tuning operations are blocked; timed-out subprocesses are terminated.
- Manual fan modes return their fan to EC automatic control when its temperature feedback is unavailable. Detected overheating still takes priority and forces full cooling.
- Voltage and clock-lock values are marked unknown at startup and after a GPU reset. A reset during tuning invalidates the result; unknown voltage settings are applied again instead of skipped.
- Power targets are checked against fresh readback for NVML/NVAPI and mVolt+, with a warning for differences greater than 1 W in either direction. Logs distinguish requested and enforced watts.
### Added
- Overlay monitor selection, including primary-display fallback when a saved display is disconnected, plus **Top center** and **Bottom center** positions.
- Regression checks for responsive subprocess/network waits, timeouts, operation serialization, resets during tuning, thermal failover and monitor selection.

## [1.6.4] - 2026-11-07
### Added
- **Center** overlay position, saved with the other overlay settings and maintained when the overlay resizes.
- **Re-check power limits** clears remembered power restrictions and reads current NVML/mVolt+ limits after an external BIOS override, without applying tuning.
### Fixed
- The power slider can include a currently observed enforced limit above the stock range; mVolt+'s theoretical maximum is not used.
- Missing or invalid mVolt+ power readback is reported as unverified instead of treating the requested wattage as enforced or caching a ceiling.
- Refresh readback queries mVolt+ again; cached mVolt+ readback is discarded after automatic NVML reconnection.
### Documentation
- Clarified that the earlier 160 W ceiling applied to tests without a BIOS override, and that configured limits and measured power draw are separate.

## [1.6.3] - 2026-11-07
### Fixed
- GPU readings after a driver/GPU reset (e.g. mVolt+ "Restart GPU" or resume from sleep): out-of-range values such as a 998277 MHz clock are rejected, and ClevoTune reconnects to NVML (and NVAPI) automatically when temperature and clock stay unreadable.
- GPU temperature falls back to the EC reading (marked "EC" on the card) while NVML is unavailable, and the safety temperature check uses it too.

## [1.6.2] - 2026-11-07
### Fixed
- A profile power value above the measured maximum of the card is reduced to that maximum, so it is not retried at every start.

## [1.6.1] - 2026-11-07
### Changed
- mVolt+ power: the enforced limit is verified with `--status`. When the card won't go above its default, the slider maximum is capped there for that driver version.
- Lowering the power limit uses `--power-cap-watts`; returning to the default uses `--return-to-percentage`.
### Fixed
- PawnIO modules already present are copied to the shared cache in `%APPDATA%\ClevoTune\modules`.

## [1.6.0] - 2026-11-07
### Added
- mVolt+ is kept in a `mVolt+` folder next to ClevoTune, installed automatically and updated from its GitHub releases (checked at most every 12 hours, or with **Check for mVolt+ updates**).
### Removed
- "Locate mVolt+…" and "Download mVolt+" buttons (replaced by the automatic local copy).

## [1.5.2] - 2026-11-07
### Fixed
- PawnIO modules are also stored in `%APPDATA%\ClevoTune\modules`, so a new program folder doesn't download them again.

## [1.5.1] - 2026-11-07
### Fixed
- mVolt+: whole-number `--power` percentage (decimals were rejected).
- mVolt+: power and voltage are sent in separate calls; `--power-cap-watts` is tried when the percentage control is unavailable.
- A power value equal to what the card already enforces is not sent again.
- The power slider is disabled if mVolt+ also refuses the power limit.

## [1.5.0] - 2026-11-07
### Added
- mVolt+ integration through its command line: power limit when the NVIDIA driver blocks NVML/NVAPI.
- **Core voltage offset (mVolt+)** slider (`--core-vdemand`), stored in profiles.
- Settings panel for mVolt+.

## [1.4.3] - 2026-11-07
### Changed
- If both NVML and the NVAPI power target refuse the power limit, it is marked as locked for that driver version and the slider is disabled.

## [1.4.2] - 2026-11-07
### Changed
- The NVAPI power target is always tried when NVML refuses, and the driver's full answer is logged.

## [1.4.1] - 2026-11-07
### Added
- NVAPI power target (client power policies) as a fallback when NVML answers *Not Supported*.

## [1.4.0] - 2026-11-07
### Changed
- English is the base language: code, interface and `.lng` keys are in English; Portuguese is a translation.
- Old Portuguese-keyed `.lng` files are converted automatically (backup `.old`).

## [1.3.4] - 2026-11-07
### Fixed
- Fans tab: the live status no longer overlaps the Preset box.
- Sensor card titles no longer overlap the extra value (e.g. "GPU CLOCK" / "MEM 7001").

## [1.3.3] - 2026-11-07
### Added
- "Start with Windows (at sign-in)" option also in Settings and in the tray menu, kept in sync.

## [1.3.2] - 2026-11-07
### Added
- README.md with full documentation.

## [1.3.1] - 2026-11-07
### Changed
- Languages moved to editable `Language\*.lng` files; custom languages supported; "Open language folder" button.

## [1.3.0] - 2026-11-07
### Added
- Multi-language interface: Portuguese, English, French, Spanish, German, Italian.

## [1.2.1] - 2026-11-07
### Added
- The last saved profile is applied automatically when the app opens (option, on by default).

## [1.2.0] - 2026-11-07
### Added
- `.exe` launcher (administrator, no console, Task Scheduler friendly).
- Load-based fan curves (CPU, GPU or max load) with load smoothing.

## [1.1.1] - 2026-11-07
### Removed
- The non-existent third fan; only the CPU and GPU fans are shown.

## [1.1.0] - 2026-11-07
### Added
- ClevoFanControl `userfancurve.cfg` import/export, fixed 40–85 °C grid, **Save curves** button.

## [1.0.0] - 2026-11-06
### Added
- First release: sensor dashboard, GPU tuning (core/memory offsets, power limit, clock limit), profiles, EC fan curves, overlay, tray, start with Windows, automatic PawnIO setup.

[1.6.3]: https://github.com/j0p3s/Clevo-tuner/releases/tag/v1.6.3
[1.6.2]: https://github.com/j0p3s/Clevo-tuner/releases/tag/v1.6.2
