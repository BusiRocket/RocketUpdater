# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- More updates run unattended. New plugins: `appstore` (`mas update` in a run
  holding sudo, the outdated list otherwise), `sparkleauto` (turns on each
  Sparkle app's own automatic checks and installs, in the container domain
  for sandboxed apps, never where `SUAllowsAutomaticUpdates` is false),
  `nodeversions` (each nvm major to its newest release with globals carried
  over; the superseded release is uninstalled unless an alias names it),
  `androidsdk` (`sdkmanager --update` with Android Studio's bundled Java,
  deferred while Studio or an emulator runs, licenses never auto-accepted),
  `uvruntime`, `pnpmglobals`, `vscodeextensions`, `cursorextensions`,
  `claudecode` and `cursoragent`.

- Scheduled runs clean what rebuilds itself: `uvcache` (`uv cache prune` with
  a lock timeout), `pnpmstore` (`pnpm store prune` on the active store),
  `condacache` (`conda clean --tarballs --index-cache`) and `dartanalysis`
  (analysis-driver files older than 30 days to the Trash). The cleanup-safety
  check allows each command only in its own plugin and rejects the flags that
  widen it, and now also catches `deno clean`, `trash`, `clear-cache`,
  `go clean`, `gem cleanup`, `brew autoremove` and `hf cache rm` anywhere else.

- `tests/plugins/plugin-test-support.bash` runs one plugin function the way
  the runner does, for the new plugin tests.

- Compact terminal interface for manual runs, in the style of Mole: a one-line
  preflight summary, a spinner with elapsed time and the latest step per
  plugin, one status line per plugin with its changes, warnings, errors and
  notes, and a closing summary with the path of the run's full log. Plugins
  report through two new levels, `echo_change` and `echo_note`, and under the
  interface every leveled message travels as a record the renderer parses.
  `--verbose`, `NO_COLOR`, pipes and `--scheduled` keep the streamed output
  (`tests/runner/compact-ui.sh`).

- `--force` terminates the run that holds the single-instance lock and takes
  it over. On 2026-09-19 the 03:15 launchd run was still on its last plugin
  at 03:32, and the only way to start a manual run was to find the lock
  holder with `lsof` and kill it by hand. The locked runner now records its
  pid in `~/Library/Caches/RocketUpdater/run.pid`; `--force` checks that the
  pid is still a `RocketUpdater.sh` process, signals its whole process tree
  with TERM (then KILL after 10s), waits for it to exit, and logs a
  `lock_forced` event. `--force --scheduled` is refused with exit 78 so
  launchd never kills a manual run (`tests/runner/lock-force.sh`).

- Compact runs keep the newest 30 `run-*.log` files in
  `~/Library/Logs/RocketUpdater/` (`tests/runner/run-log-pruning.sh`).

### Changed

- Helm: a plugin binary that does not match its published release is moved to the Trash right after the update, so it cannot run before someone reviews it.
- Microsoft AutoUpdate 2.0.0 installs pending updates (`msupdate --install`,
  never `--terminate`) and sets MAU to download on its own.
- Helm 2.0.0 runs `helm plugin update` for each plugin before the checksum
  verification, which now covers what was just installed.
- Homebrew upgrades `flutter`, `lightkey` and `warp` greedily, and `macfuse`
  in a run holding sudo. `miniforge` and `gcloud-cli` stay excluded.
- Deno 2.0.0 runs `deno clean` when origin storage is empty and no deno process
  runs; with origin data present it still only previews.
- Yarn metadata 2.0.0 moves files older than 30 days to the Trash instead of
  only reporting them.
- Conda reports a failed environment update as a failure instead of a warning
  followed by "updated", and no longer calls base updated when only Conda moved.
- Whisper models are reported when only Hugging Face copies exist; the
  hard-coded checkpoint note is gone.
- PEAR skips `clear-cache` when its cache directory does not exist.

- Mole 3.0.0: a manual run now cleans with `mo clean` instead of only
  previewing it, and reports the freed total. Scheduled runs stay dry-run
  only. The cleanup-safety check allows exactly that call and now also
  catches `mo clean` followed by a redirect. The real clean runs only when
  `~/.config/mole/whitelist` protects `~/Library/Logs/RocketUpdater` and
  `~/Library/Caches/RocketUpdater`, because Mole's user sweep otherwise
  deletes RocketUpdater's own logs and lock mid-run
  (`tests/plugins/mole.sh`, `tests/runner/cleanup-safety.sh`).

- Standing policy reminders (removal stays manual, feed versions are evidence
  only, and similar) are notes, not warnings, so real warnings stand out.
- A degraded preflight no longer tells a manual run that heavy work is
  deferred; only a scheduled run defers, and only it says so.

- Preflight: Backblaze counts as the backup. A `bz_done_*.dat` transmit log
  newer than 7 days under `/Library/Backblaze.bzpkg/bzdata/bzbackup/bzdatacenter`
  reports `backup=backblaze`; Time Machine is only the fallback signal
  (`backup=timemachine`, formerly `configured`), and the `backup=none`
  warning names both. Both Macs back up with Backblaze and never with Time
  Machine, so every run used to warn about a missing Time Machine
  destination (`tests/runner/preflight-backup.sh`).

### Fixed

- The `msupdate` plugin skips at once when Microsoft's root helper
  `com.microsoft.autoupdate.helper` is disabled. The install cannot finish
  without it and used to wait out its 25 minutes
  (`tests/plugins/msupdate.sh`).

- The `androidsdk` plugin gives `sdkmanager` a Java path without spaces.
  `sdkmanager` expands it unquoted, so Android Studio's bundled Java broke its
  version check and every run printed "integer expression expected"
  (`tests/plugins/androidsdk-java-path.sh`).

- The runner calls `gtimeout` instead of `timeout`. macOS 27.3.1 ships its own
  `/usr/bin/timeout`, so Homebrew's coreutils no longer links the unprefixed
  name and every run stopped at preflight. A failed preflight now also names
  what failed instead of saying only "invalid configuration"
  (`tests/runner/preflight-failure-reason.sh`).

- The `homebrew` plugin upgrades node before the other formulae, so upgrading
  one of its libraries on its own no longer leaves node unable to start.

- A node that cannot start no longer blocks its own upgrade. When an earlier
  dependency upgrade breaks node, the `homebrew` plugin upgrades node without
  the global npm comparison and fails only if npm still cannot start.

- nvm: a major already on its newest release no longer fails the plugin.
  `nvm install --reinstall-packages-from` refuses a release that is already
  installed, so every run ended "Failed: nodeversions"; the newest release is
  now resolved with `nvm version-remote` first and a current major is left
  alone (`tests/plugins/nodeversions.sh`).
- uv: a tool installed from a local checkout (editable, directory or path
  source) is skipped. `worker` had become a Go project, so
  `uv tool upgrade worker` failed with no `pyproject.toml`, and a successful
  reinstall would have overwritten the Go binary at `~/.local/bin/worker`
  (`tests/plugins/uvtools.sh`).
- Homebrew: a pinned formula is reported as a note and no longer fails the
  plugin. `brew upgrade` exits non-zero on it, so with mysql pinned on the
  office Mac every run ended "Homebrew items failed: mysql"
  (`tests/plugins/homebrew-pinned-foreign-cask.sh`).
- Homebrew: in a run without sudo, a cask whose app in /Applications belongs
  to another user is left with a warning. On a Mac whose Homebrew is shared
  between accounts brew needs sudo to take the app over, and failing there
  left its backup copy in the Caskroom, which made every later upgrade refuse
  with "It seems there is already an App at": on 2026-11-24 one scheduled run
  left 34 copies, about 15 GB.
- Homebrew: a formula that is poured but left unlinked now gets one error
  naming it and `brew link --overwrite --dry-run <name>`, instead of only the
  link conflict listing. On 2026-10-11 pillow and pydantic were blocked by
  pillow and typing_extensions that pip had installed into Homebrew's Python
  site-packages; removing the pip copies and running `brew link` fixed the
  machine (`tests/plugins/homebrew.sh`).
- Homebrew: a cask disabled upstream (jet-pilot) is reported as a warning
  and not "upgraded": brew lists it as outdated forever and its upgrade
  exits 0 having done nothing.
- Yarn: when `yarn --version` prints no version, the plugin fails with what
  yarn said instead of reporting "Detected version .x"
  (`tests/plugins/yarn-version.sh`).
- Mole: the version is the first non-empty line of `mo --version`, which
  opens with a blank line, so it is no longer reported as `unavailable`
  (`tests/plugins/mole.sh`).
- Microsoft AutoUpdate: "XPC Connection to updater invalidated" is a skip with
  that reason, not an empty inventory reported as success.

- macOS plugin (`plugins/osx.sh` v2.2.0): the download runs without a
  controlling terminal. `softwareupdate -d -r` opens `/dev/tty` for the
  volume-owner password of a listed macOS release, so a manual run in a
  terminal sat on `Password:` until the plugin's 1800s timeout (exit 124 on
  2026-09-19 at 03:44, with macOS 26.7 and macOS 27 listed) while the
  download log stayed empty. The call now goes through
  `run_without_controlling_tty` (perl `POSIX::setsid`), where the prompt
  fails at once with `Failed to authenticate` and the plugin reports the
  known limit in about 20 seconds, as scheduled runs already did. `/usr/bin/perl`
  joins the preflight's required binaries
  (`tests/plugins/osx-no-controlling-tty.sh`).
- Homebrew plugin: upgrading the node formula no longer fails the global npm
  integrity guard. The formula ships npm itself, so the upgrade rewrites that
  package by design; the guard judged it as foreign damage
  (`integrity_violation package=npm kind=changed`) and failed every node
  upgrade, 26.8.2 to 26.9.0 on 2026-09-19 on both machines. The packages a
  formula owns are now read from `brew ls --verbose` and left out of the
  comparison, so only packages the formula does not own can still trip it.
- macOS plugin (`plugins/osx.sh` v2.1.0): preparing a macOS release for
  install asks for a volume owner's password even under sudo, so a run
  without a terminal always failed once one was listed — macOS 27 on the
  MacBook (`Failed to authenticate`) and macOS 26.7 on the Mac mini
  (`com.apple.LocalAuthentication ... Password rejected (3)`) on 2026-09-19.
  The plugin now recognises a listed macOS release together with either
  wording, reports the release as a manual install from System Settings, and
  succeeds; every other download failure still fails, and the sudoers argv is
  unchanged. Labels are matched on the word `macOS` alone because Apple
  follows it with a non-breaking space.
- Homebrew plugin (`plugins/homebrew.sh` v2.1.0) no longer hangs when a cask
  upgrade calls `sudo` in a run without a root grant. Plugins have no stdin, so
  the prompt never returned and the scheduled run of 2026-09-12 waited on
  `dotnet-sdk` until the plugin timeout killed brew. When `SUDO_AVAILABLE` is
  not `true` the plugin now exports `SUDO_ASKPASS=/usr/bin/false`, which makes
  brew call `sudo -A` and fail that one cask immediately; the other casks and
  the rest of the run continue.

### Added

- Helm plugin checksum verification (`plugins/helm.sh` v1.1.0). Every installed
  helm plugin binary is proved byte-identical to the release the project
  published: the checksums file is fetched, the release archive is confirmed
  against it, and only then is the archived binary streamed into `shasum` and
  compared with what is installed. This is the check `helm-diff`'s own
  `install-binary.sh` claims in a comment to perform and does not. A mismatch
  fails the plugin; a download that cannot be verified warns instead, because a
  network failure says nothing about the installed file. Verified references
  are cached per plugin and version under
  `~/Library/Caches/RocketUpdater/helm-references`, so a steady-state run costs
  one local hash rather than a re-download.
- Launchd-safe runner: native `lockf` single-instance locking, static plugin
  metadata validation without executing plugin code, per-plugin child
  processes with bounded timeouts, structured 0600 event logging, and a
  fail-closed preflight (`--preflight-only`) that records disk, power, load,
  backup, FDA, DNS, and required binaries.
- Mode-aware CLI: `--scheduled` updates and reports with zero reachable
  deletion and no sudo probing; a TTY-only `--clean <homebrew|npm|sparkle|all>`
  dispatches guarded, typed-confirmation cleanup operations.
- Global npm package-tree integrity snapshots around `npm install -g` and the
  Homebrew `node` formula upgrade; damage to any non-target package stops
  further global updates and is logged as a structured integrity event.
- New verified plugins: `brewhealth`, `gopls`, `helm` (inventory), `msupdate`
  (inventory), `uvtools`, `sparkledrift` (feed evidence), `sparklecache`
  (staged-installation report), `cargosources`, `composerbackups`,
  `yarnmetadata`, `deno`, `platformio`, `bun`, and `whispermodels` — every one
  update- or report-only, with bounded timeouts and truthful exit statuses.
- Guarded `--clean sparkle` operation that removes only verified obsolete
  stopped-app ChatGPT Sparkle staged installations after a typed confirmation
  and a byte-identical re-enumeration; `PersistentDownloads` stays report-only.

### Changed

- Homebrew 2.0.0: per-item formula and cask upgrades (greedy only for
  `codexbar` and `goplaces`), no blanket `--greedy` retries, and
  `brew cleanup` moved behind the manual `--clean homebrew` guard.
- Docker 2.0.0 and Mole 2.0.0 are report-only (`docker system df`,
  `mo clean --dry-run`); all pruning is a recorded human decision.
- OSX 2.0.0 downloads updates with `softwareupdate -d -r` only, reports
  restart-required as a terminal state, and reports Chrome caches instead of
  deleting them; `sudo purge` is gone.
- Composer, Conda, DevCaches, NPM, and Yarn 2.0.0 no longer delete any cache;
  npm cache removal lives only behind the manual `--clean npm` guard, and the
  NPX plugin is retired with its `_npx` size folded into the npm report.
- A missing tool now skips a plugin with status 20, and core update failures
  return nonzero instead of hiding behind warnings.
- The `omzsh` plugin retries a failed `git pull` up to three times. A dropped
  TLS handshake to github.com (`LibreSSL SSL_connect: SSL_ERROR_SYSCALL`) is a
  transient network failure that succeeds on the next attempt, and one blip
  should not fail an entire unattended run; a remote that stays unreachable is
  still reported as a failure. A missing Oh My Zsh now skips with status 20
  instead of reporting success.
- The `pear` plugin resolves PEAR's real package tree instead of trusting
  php.ini's `include_path`. Homebrew's php formula points the path at a
  skeleton inside the Cellar while the packages live under the prefix, which
  made every `pear`/`pecl` command die with
  `Failed opening required 'Console/Getopt.php'`. It also leaves the `PEAR`
  package itself to `brew upgrade php` under a Homebrew-managed PHP, because
  upgrading it tries to replace read-only Cellar binaries and can only end in
  `ERROR: commit failed`; the remaining packages are upgraded individually.
- `brewhealth` splits severity: a formula whose dependency is missing fails the
  run, while `brew doctor` and the autoremove preview are reported without
  failing. `brew doctor` is advisory by Homebrew's own definition and always
  has something to say on a lived-in machine, so failing on it made every run
  permanently red and taught the reader to ignore failures.
- The `pear` plugin no longer parses a PHP stack trace as the PECL package
  list. A broken PEAR install makes `pecl list` die with a fatal error, and the
  old code turned its stack-trace lines into package names, attempting eight
  bogus upgrades of `Warning:`, `Fatal`, `Stack`, `#0`-`#3` and `thrown`. The
  listing must now succeed, and only names matching a package-name pattern are
  upgraded.
- `report_mole` raises Mole's own `MOLE_TIMEOUT_DISK_VERIFY_SEC` size-check
  budget to 120 seconds and treats a dry run that Mole itself abandons as an
  incomplete measurement (status 20) rather than a failure, so an informational
  report cannot mark a whole scheduled run failed. Any other nonzero exit, or
  unrecognized output, still fails loudly. It also reports the binary's SHA-256
  as its identity because this Mole build exposes no version string.

- Root access is requested once at the start of a run, while stdin is still the
  terminal, and the grant is refreshed until the run finishes so it does not
  expire before the steps that need it. Declining continues the run.

### Changed

- Privileged steps in the `pear` plugin fall back to an unprivileged attempt
  instead of being skipped: without a grant, and also when the privileged
  command itself fails for any reason.

### Fixed

- A failed `pear`/`pecl` upgrade is reported as a failure. The plugin returned
  success unconditionally, so the summary could claim every plugin succeeded
  with `ERROR: commit failed` on screen.
- When a privileged attempt fails, the reason is printed. It was discarded, so
  "retrying without sudo" read the same whether sudo was refused, the ticket had
  expired, or the command itself errored.
- The `gcloud` plugin repairs the `gcloud-cli` cask after Homebrew reverts its
  upgrade. The cask's postflight builds a Python virtualenv by pip-installing
  wheels from github.com; under the `brew` process that pip fails DNS resolution
  and the upgrade rolls back, leaving the SDK files at the new version but the
  `bin` wrappers unlinked so `gcloud` disappears from `PATH`. The plugin now
  runs after Homebrew and, idempotently, relinks the wrappers and rebuilds the
  optional virtualenv, both of which succeed outside the `brew` environment.

## [1.0.0] - 2026-08-03

First tagged release. The tool has been in daily use for some time; this entry
covers what it contains, with the changes since the previous cleanup called out
individually.

### Added

- Plugin architecture: each updater is a self-contained script under `plugins/`
  exposing an `update_<name>` function, sourced and dispatched by
  `RocketUpdater.sh`. Fourteen ship with it: `homebrew`, `composer`, `conda`,
  `gcloud`, `npm`, `npx`, `omzsh`, `pear`, `rust`, `yarn`, `docker`,
  `devcaches`, `mole`, `osx`.
- Priority-based execution order. Plugins declare `PLUGIN_PRIORITY` in the style
  of SysV init sequence numbers, so updaters run before cleanup and system
  updates run last. Only the plugins whose position matters declare one; the
  rest default to 50 and tie-break alphabetically. The resolved order is printed
  at the start of a run.
- Run a single plugin with `./RocketUpdater.sh <plugin>`.
- Summary report counting successful, failed and skipped plugins, naming the
  ones that failed, and exiting non-zero when any did.
- `DISABLE=true` to turn off an individual plugin.
- `scripts/format.sh` (shfmt), `scripts/lint.sh` (shellcheck) and
  `scripts/test-regressions.sh`.

### Fixed

- A plugin reading stdin no longer truncates the run. The plugin list is read on
  fd 3, and plugins are given no stdin at all, so a tool that prompts gets EOF
  and fails on the record instead of stalling the run on a question written to a
  discarded stderr.
- The `yarn` plugin no longer blocks forever when `yarn` is a Corepack shim. The
  shim enables Corepack's download prompt, which asks on stdin before fetching
  the pinned release; the plugin now disables it, keeping the download.
- The `pear` plugin degrades instead of failing when sudo has no cached
  credentials: it checks once, then skips the privileged steps with a message
  naming the fix.
- A single broken cask or formula no longer aborts the Homebrew step or skips
  its cleanup.
- Homebrew tap-trust prompts no longer cause formulae to be silently skipped.
- Oh My Zsh custom plugins and themes with local changes are stashed and
  restored around the update instead of blocking it.
- Cargo-installed binaries update through `cargo install-update`.
- Conda skips the base environment when updating Python and avoids dependency
  conflicts during package updates.

### Changed

- The whole tree is shfmt-formatted and passes shellcheck at its strictest
  severity. Project-wide policy lives in `.shellcheckrc`.

[1.0.0]: https://github.com/BusiRocket/RocketUpdater/releases/tag/v1.0.0
