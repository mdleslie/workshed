## Learned User Preferences

- Apply code changes in place on the `workshed` branch rather than an isolated git worktree.
- Prefer a minimal patch to existing scripts; refactor into functions only if asked later.
- Treat `WorkshedAppInstaller.sh` as a clean-install script; already-installed skip paths are mainly for debugging.
- Judge installer package availability and behavior for Pop!_OS 26.04, not the current debug machine.
- Keep the current `ubuntu-restricted-extras` install path; it was tuned through repeated failures.
- Leave Arkive’s dependency on `/mnt/LandingDrive` unchanged even if the installer does not mount that disk.
- The installer logrotate drop-in is intentionally named `/etc/logrotate.d/arkive_files`.
- Install the newest fully rolled-out Proton Stable `.deb`; skip partial rollouts.
- Arkive summaries should print to both the terminal and that run’s log, with separate Moved and Duplicates removed totals.
- Arkive should write a timestamped log on each run and keep older logs.

## Learned Workspace Facts

- This repo is a personal Bash workshed of setup scripts and helper tools; the working branch is `workshed`.
- `WorkshedAppInstaller.sh` is the Pop!_OS 26.04 installer; `Fedora_install.sh` targets Fedora Cosmic Spin; `DAW_Install.sh` and `Uninstall_DAW.sh` are a separate audio stack.
- On Pop!_OS/Ubuntu 26.04 the installer remaps `p7zip-rar` to `7zip-rar`; `gamescope` stays in the gaming package list for that target.
- The installer installs Proton Mail, Pass, and Meet from official `.deb` packages and omits Proton VPN on purpose.
- `arkive_files.sh` (alias `store`) moves files older than 30 days from `/mnt/LandingDrive/Drop Folder` to `/mnt/repo/Vault/Temp` and writes `~/logs/arkive/move_logs_YYYY-MM-DD_HHMMSS.log`.
- Same relative path and size at the vault is a duplicate: keep the vault copy and delete the source; same name with a different size is renamed with a `_NNNN` suffix.
- `/mnt/LandingDrive` is required by arkive and is left unmounted by the installer and commented out in the repo `fstab` by design.
- The installer downloads `update.sh` and `arkive_files.sh` from the GitHub `workshed` branch into `/usr/bin`.
