# Brewfile: packages installed with `brew bundle` on both macOS and Linux.
# apt-only and Linux desktop packages live in install.sh behind the Linux guard.

# cli tools
brew "git"
brew "tmux"
brew "tree"
brew "htop"
brew "ripgrep"
brew "jq"
brew "direnv"
brew "grc"
# fish and zsh are installed by install_shells in install.sh
brew "shellcheck"
brew "universal-ctags"
brew "markdown"
brew "grpcurl"
brew "kind"
brew "nmap"
brew "gnutls"

# language runtimes are managed by asdf (see install_runtimes in install.sh)
brew "asdf"
brew "pipenv"

# language servers and c/c++ tooling
brew "llvm"
brew "ccls"
brew "bash-language-server"
brew "typescript-language-server"

# build deps
brew "bison"
brew "autoconf"
brew "automake"
brew "openssl@3"
brew "libxml2"
brew "bzip2"
brew "readline"
brew "libxslt"
brew "icu4c"

# ai coding tools (both OSes; claude-code is a cask with linux builds)
brew "opencode"
brew "ollama"
cask "claude-code"

if OS.mac?
  tap "d12frosted/emacs-plus"
  cask "emacs-plus-app"
  cask "iterm2"
  cask "copilot-cli"
  cask "brave-browser"
  cask "firefox"
  cask "gimp"
  cask "vagrant"
  cask "virtualbox"
  cask "docker-desktop"
end

if OS.linux?
  # emacs-plus is macOS-only
  brew "emacs"
end
