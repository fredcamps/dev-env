# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This repo sets up a personal workstation on **macOS** or **Linux (Ubuntu/Debian)**.

- `install.sh` installs packages and language runtimes, then copies dotfiles into `$HOME`.
- `Brewfile` lists the Homebrew packages for both operating systems.
- `sync-gists.sh` syncs dotfiles between `$HOME` and the gists: `--push` (home → gist) or `--pull` (gist → home), without running the whole install.
- `tests/smoke.sh` runs both scripts end to end without side effects.
- Dotfiles live in git submodules (private gists), not in this repo.

Package managers, by job:

| What                                    | Installed by                       |
|-----------------------------------------|------------------------------------|
| CLI tools, libraries, C/C++ (`llvm`)    | Homebrew (`Brewfile`), both OSes   |
| macOS GUI apps                          | Homebrew casks (`if OS.mac?`)      |
| Language runtimes, Terraform            | asdf (`ASDF_TOOLS` in install.sh)  |
| Kernel, desktop apps, Docker engine     | apt, Linux only                    |
| Global npm packages (`typescript`)      | npm inside the asdf Node.js        |

## Checking a change

There is no build or CI. Run these after every change:

```bash
tests/smoke.sh                                       # end-to-end smoke test (~55 checks)
bash -n install.sh sync-gists.sh                     # syntax
shellcheck install.sh sync-gists.sh tests/smoke.sh   # lint
brew bundle check --file=Brewfile --verbose          # what's missing; installs nothing
```

`shellcheck install.sh` reports one info-level SC1091 (it can't follow `/etc/os-release`). That one is expected.

**Never run `install.sh` to test a change.** It uses `sudo`, adds apt repos, installs packages, and overwrites files in `$HOME`. Use the smoke test instead.

What `tests/smoke.sh` does:
- `install.sh`: runs the whole script under `env -i` with a throwaway `$HOME`, a fake `uname` (Linux, macOS, other) and logging stubs for every command with side effects (`sudo`, `apt-get`, `brew`, `asdf`, `git`, `curl`, ...). Checks the order of steps and which commands ran.
- `sync-gists.sh`: runs against local bare repos standing in for the gists; never touches the real ones.
- When `install.sh` starts calling a new command with side effects, add a stub for it in `make_stubs`, or the test will run the real command.

Submodules need SSH access to the gists:

```bash
git submodule update --init
git submodule status          # a leading '-' means not initialized
```

## How install.sh works

The script is a set of functions with a short main flow at the bottom.
`OS="$(uname -s)"` is set at the top, and Linux-only steps check it.

Steps, in order:

1. **`install_apt_linux`** (Linux) — Homebrew's prerequisites, kernel and desktop packages, and the `-dev` libraries asdf needs to compile runtimes. Any OS other than Linux or macOS stops here with an error.
2. **`install_brew`** — On macOS, requires the Xcode Command Line Tools (asks you to re-run if missing). Installs Homebrew if absent, then loads it with `brew shellenv` from the default location (`/opt/homebrew`, `/usr/local`, or `/home/linuxbrew/.linuxbrew`).
3. **`install_brew_packages`** — `brew bundle --file=Brewfile`.
4. **`install_runtimes`** — For each tool in `ASDF_TOOLS`: add the asdf plugin, install a version, and set it as the user default (`~/.tool-versions`). `latest_version` picks the version:
   - `nodejs`: newest LTS (from nodejs.org, needs `jq`)
   - `java`: newest `openjdk-N` release
   - everything else: newest plain `x.y.z` (skips rc, dev, and Python's `t` builds)
5. **`install_node_globals`** — `npm install -g typescript` into the asdf Node.js, then `asdf reshim nodejs` so `tsc` works. Global npm packages belong to one Node version, so re-run this after a Node upgrade.
6. **`sync_dotfiles`** — Updates the submodules and rsyncs `dotfiles/` and `dotfolders/` into `$HOME`. On Linux, enables the `emacsd` systemd user service.
7. **`install_shells`** — `brew install fish zsh`, then oh-my-fish and fisher plugins (skipped if `~/.local/share/omf` exists). zsh is installed but not made the login shell.
8. **Linux only** — `install_waydroid`, `install_desktop_linux` (gpaste, Firefox from Mozilla's apt repo, Docker, VirtualBox, Vagrant from HashiCorp's apt repo, keylock indicator), then `cleanup_linux`.

### Where the dotfiles come from

- `dotfiles/` — files copied to the top of `$HOME`.
- `dotfolders/` — mirrors paths under `$HOME`: fish config, systemd user units, xfce4 terminal, `.ssh`.
- `.fonts/` — the only config stored directly in this repo.
- Submodules are updated with `--remote`, so they follow each gist's latest commit, not the pinned one.

## Syncing dotfiles with the gists

`./sync-gists.sh` (dry run) lists the gist files whose copy in `$HOME` differs. `./sync-gists.sh --push` copies them into the submodules, commits (`chore: sync dotfiles from home`) and pushes to each gist's default branch.

`./sync-gists.sh --pull` moves each submodule to its gist's latest commit (`git submodule update --remote`), then copies every tracked file that differs or is missing into `$HOME`. An existing home file is first saved as `<file>.bak` (one level: the next pull replaces it).

- Only files the gist already tracks; files missing from `$HOME` are reported, never deleted.
- `dotfolders/.ssh` is always skipped.
- Refuses to push when the gist has commits the local submodule lacks (`git submodule update --remote <path>` first).
- Refuses to pull when a submodule has uncommitted edits (e.g. left by a refused push), so unpushed changes aren't lost.
- It copies **home → gist**: a stale file in `$HOME` overwrites a newer gist version. Check the dry run first.
- Afterwards, record the new submodule commits in this repo (`git add dotfiles dotfolders`).

## Conventions

**Where a new tool goes**
- In the `Brewfile`, if Homebrew has it on both OSes.
- In an `if OS.mac?` cask block, if it's a macOS GUI app.
- In a Linux-only apt function, if Homebrew can't provide it on Linux.
- In `ASDF_TOOLS`, if it's a language runtime or a versioned CLI like Terraform.

**Exception: C/C++ uses Homebrew, not asdf.** asdf's plugin index has no LLVM plugin (community ones often build from source). Also, `ccls` is built against Homebrew's `llvm`, so a second LLVM from asdf could drift from it.

**Writing shell code**
- One function per job, with a `# name does X` comment above it.
- On failure, stop loudly: `|| { echo "<< ..." >&2; exit 1; }`.
- Guard re-runs with `command -v <tool>` or a directory check. Don't use `which`: tools like asdf or omf can be shell functions, not files.
- Keep it compatible with macOS's `/bin/bash` 3.2: no associative arrays, no `${var,,}`, no `mapfile`. `sort -V` works on both OSes.
- Loop over command output with `done < <(cmd)`, not `cmd | while`: in the pipe form the loop runs in a subshell, so `exit` there doesn't stop the script.

## Gotchas

**Safety**
- `dotfolders/.ssh` probably holds keys. Never read, print, or diff it.
- The rsync into `$HOME` overwrites files without a backup, including `~/.gitconfig`, `~/.gitmessage` and the zsh files from the `dotfiles` gist. Treat changes to `sync_dotfiles` as destructive, and keep gist and `$HOME` in step (edit one, then sync).

**macOS**
- Some Homebrew packages are keg-only, meaning not on `PATH`: `bison`, `openssl@3`, `libxml2`, `bzip2`, `readline`, `libxslt`, `icu4c`. Builds that need them must set `LDFLAGS`, `CPPFLAGS`, or `PKG_CONFIG_PATH`.
- `llvm` is keg-only too, so `clang` still means Apple's clang. Homebrew's is in `$HOMEBREW_PREFIX/opt/llvm/bin` and has to be added to `PATH` in the shell config. There's no prebuilt `llvm` for Intel Macs; it compiles from source there.
- `libmcrypt` has no Homebrew formula; it's installed with apt on Linux only.
- Vagrant and VirtualBox come from casks. VirtualBox's first launch needs its system
  extension approved in System Settings → Privacy & Security, or VMs won't start.

**Linux**
- Emacs comes from Homebrew (`/home/linuxbrew/.linuxbrew/bin/emacs`), but `emacsd.service` in the systemd gist still runs `/usr/bin/emacs` and `/usr/bin/emacsclient`. It will fail until that unit is updated.
- Waydroid needs Wayland. For Xorg, `install_waydroid` writes `~/.local/bin/waydroid-x11`, which runs Waydroid inside a nested Weston window. Waydroid's docs don't cover this setup.
- `llvm` is linked normally, so `clang` is Homebrew's.

**Shell config (zsh files in the `dotfiles` gist)**
- zsh reads `.zshenv` (every shell), then `.zprofile` (login), then `.zshrc` (interactive).
- `.zshenv` sets `ASDF_DATA_DIR` (default `~/.asdf`). asdf 0.16+ (a Go binary, no `asdf.sh`) and the oh-my-zsh asdf plugin use that; nothing here reads `ASDF_DIR`, so don't reintroduce it or an `asdf.sh` loader.
- `.zprofile` builds `PATH`: `~/.local/bin`, asdf shims, Homebrew `bin`/`sbin`, then system dirs; exports `HOMEBREW_PREFIX` and `BREW_PATH`; loads the direnv hook last, once Homebrew is on `PATH`.
- On macOS, `/etc/zprofile` runs `path_helper` after `.zshenv` and moves system dirs to the front, so anything that must come first goes in `.zprofile`.
- Never leave an empty entry in `PATH` (e.g. an unset variable in `A:${B}:C`): it means the current directory.

**Known stale bits**
- `apt-key` for the Docker repo (deprecated).
- fisher is fetched from `git.io` and uses the old `fisher add` syntax (v4 uses `fisher install`).
- `.gitmodules` lists `dotfiles` twice.
