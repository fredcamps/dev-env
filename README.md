fredcamps/dev-env

# My dotfiles and installation script for personal environment

Sets up a workstation on **macOS** or **Linux (Ubuntu/Debian)**: packages, language
runtimes, shells and dotfiles.

## Requirements

- macOS, or Ubuntu/Debian with `sudo`.
- SSH access to GitHub (the dotfiles are private gists, pulled in as git submodules).
- macOS: Xcode Command Line Tools. If missing, the script starts their installer; run it
  again when that finishes. Homebrew is installed for you.

## Install

```bash
git clone git@github.com:fredcamps/dev-env.git
cd dev-env
./install.sh
```

- Run it from the repo root.
- Safe to re-run: installed packages are skipped, but dotfiles are copied into `$HOME`
  again every time.

## What it installs

| Tool | macOS | Linux |
|------|-------|-------|
| Package manager | Homebrew | apt (system packages) + Homebrew |
| CLI tools, libraries, `llvm`/`ccls` | `Brewfile` | `Brewfile` |
| Apps | casks in `Brewfile` (Emacs, iTerm2, Firefox, Brave, GIMP, Vagrant, VirtualBox, ...) | apt: Firefox, Docker, VirtualBox, Vagrant, Waydroid, ... |
| Python, Go, Node.js (LTS), Ruby, Rust, Java, Terraform | asdf | asdf |
| TypeScript (`tsc`) | npm, in the asdf Node.js | npm, in the asdf Node.js |
| Shells | zsh, fish (+ oh-my-fish/fisher plugins) | zsh, fish (+ oh-my-fish/fisher plugins) |

Then it copies the dotfiles from the submodules into `$HOME`.
**This overwrites existing files there without a backup.**

## After installing

1. Open a new terminal. The dotfiles' `.zprofile` puts `~/.local/bin`, the asdf shims and
   Homebrew on your `PATH`.
2. Optional: make zsh your login shell with `chsh -s "$(command -v zsh)"`.
3. macOS: approve VirtualBox in System Settings → Privacy & Security, or Vagrant VMs
   won't start.
4. Linux on Xorg: run Android apps with `waydroid-x11`.

## Sync your dotfiles

Edited a file in `$HOME`? Push it to the gists:

```bash
./sync-gists.sh          # dry run: shows which files differ
./sync-gists.sh --push   # commits and pushes them to the gists
git add dotfiles dotfolders && git commit -m "chore: update dotfiles"
```

Changed a gist on another machine? Pull it into `$HOME`:

```bash
git submodule update --remote && ./sync-gists.sh   # preview: files listed would be overwritten
./sync-gists.sh --pull                             # overwrites them; old copies kept as <file>.bak
```

- Only files already in a gist are synced. `dotfolders/.ssh` is never synced.
- Push copies home → gist and pull copies gist → home: check the dry run first, so an old
  file doesn't overwrite a newer one.
- Pull also creates files missing from `$HOME`, including Linux-only ones on macOS.

## Customize

- Packages: edit `Brewfile` (use the `if OS.mac?` / `if OS.linux?` blocks for one OS).
- Language runtimes: edit `ASDF_TOOLS` at the top of `install.sh`.

## Test changes

Never test by running `install.sh`. Use the smoke test, which runs both scripts with
stubbed commands, a throwaway `$HOME` and fake gists:

```bash
tests/smoke.sh
shellcheck install.sh sync-gists.sh tests/smoke.sh
brew bundle check --file=Brewfile --verbose
```
