#!/bin/bash
#
# Author : Fred Campos fredcamps/dev-env
# Script for installing my env apps on linux (apt + homebrew) and macos (homebrew)
#
USER_NAME="$(whoami)"
DIR="$(pwd)"
OS="$(uname -s)"
# language runtimes installed with asdf; see latest_version for how each is picked
ASDF_TOOLS="python golang nodejs ruby rust java terraform kubectl"

# install_apt_linux installs apt-only packages: homebrew prerequisites, kernel and
# desktop bits, and the build deps asdf needs to compile language runtimes.
install_apt_linux() {
    echo "<< installing apt packages"
    sudo apt-get update || exit 1
    sudo apt-get install -y \
         build-essential procps curl file git unzip \
         software-properties-common ca-certificates gnupg \
         linux-lowlatency linux-tools-lowlatency xserver-xorg-core \
         xclip iotop xchm gimp \
         libssl-dev zlib1g-dev libbz2-dev libreadline-dev libsqlite3-dev \
         libffi-dev liblzma-dev tk-dev libyaml-dev libncurses-dev \
         libxml2-dev libxslt1-dev libicu-dev libmcrypt-dev libdbus-1-dev || exit 1
    echo "<< installing apt packages [end]"
}

# install_brew installs homebrew when it is missing and loads its environment
# (PATH, HOMEBREW_PREFIX) into this shell.
install_brew() {
    if [ "${OS}" = "Darwin" ] && ! xcode-select -p >/dev/null 2>&1; then
        xcode-select --install
        echo "<< finish the Xcode Command Line Tools install, then re-run" >&2
        exit 1
    fi
    if ! command -v brew >/dev/null 2>&1 && ! load_brew_env; then
        echo "<< installing homebrew"
        NONINTERACTIVE=1 /bin/bash -c \
            "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || exit 1
        load_brew_env || { echo "<< homebrew not found after install" >&2; exit 1; }
    fi
}

# load_brew_env evals `brew shellenv` from the first default homebrew prefix found.
# Returns 1 when no brew binary exists in any default prefix.
load_brew_env() {
    local brew_bin
    for brew_bin in /opt/homebrew/bin/brew /usr/local/bin/brew \
                    /home/linuxbrew/.linuxbrew/bin/brew; do
        if [ -x "${brew_bin}" ]; then
            eval "$("${brew_bin}" shellenv)"
            return 0
        fi
    done
    return 1
}

# install_brew_packages installs everything listed in the Brewfile.
install_brew_packages() {
    echo "<< installing brew packages"
    brew bundle --file="${DIR}/Brewfile" || exit 1
    echo "<< installing brew packages [end]"
}

# latest_version prints the newest stable version of an asdf tool:
# nodejs -> newest LTS release (from nodejs.org), java -> newest openjdk-N GA build,
# anything else -> newest plain x.y.z version (skips rc/dev/free-threaded builds).
latest_version() {
    case "$1" in
        nodejs)
            curl -fsSL https://nodejs.org/dist/index.json \
                | jq -r '[.[] | select(.lts != false)][0].version' \
                | sed 's/^v//'
            ;;
        java)
            asdf list all java | grep -E '^openjdk-[0-9]+(\.[0-9]+)*$' \
                | sed 's/^openjdk-//' | sort -V | tail -n 1 | sed 's/^/openjdk-/'
            ;;
        *)
            asdf list all "$1" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1
            ;;
    esac
}

# install_runtimes installs each tool in ASDF_TOOLS with asdf and sets it as the
# user default in ~/.tool-versions.
install_runtimes() {
    local lang version
    echo "<< installing language runtimes"
    for lang in ${ASDF_TOOLS}; do
        if ! asdf plugin list 2>/dev/null | grep -qx "${lang}"; then
            asdf plugin add "${lang}" || { echo "<< asdf plugin add ${lang} failed" >&2; exit 1; }
        fi
        version="$(latest_version "${lang}")"
        if [ -z "${version}" ] || [ "${version}" = "openjdk-" ]; then
            echo "<< no stable version found for ${lang}" >&2
            exit 1
        fi
        asdf install "${lang}" "${version}" || { echo "<< asdf install ${lang} ${version} failed" >&2; exit 1; }
        asdf set -u "${lang}" "${version}" || { echo "<< asdf set ${lang} ${version} failed" >&2; exit 1; }
    done
    echo "<< installing language runtimes [end]"
}

# install_node_globals installs global npm packages (typescript) into the
# asdf-managed nodejs and reshims so their binaries (tsc) get asdf shims.
install_node_globals() {
    local shims="${ASDF_DATA_DIR:-${HOME}/.asdf}/shims"
    echo "<< installing node global packages"
    PATH="${shims}:${PATH}" npm install -g typescript \
        || { echo "<< npm install -g typescript failed" >&2; exit 1; }
    asdf reshim nodejs || { echo "<< asdf reshim nodejs failed" >&2; exit 1; }
    echo "<< installing node global packages [end]"
}

# sync_dotfiles pulls the config submodules and copies them into $HOME,
# overwriting existing files.
sync_dotfiles() {
    echo "<< reloading confs"
    git submodule update --init || exit 1
    git submodule update --recursive --remote || exit 1
    rsync -rv --exclude=.git "${DIR}/dotfiles/"  "${HOME}" || exit 1
    rsync -rv --exclude=.git "${DIR}/dotfolders/" "${HOME}" || exit 1
    if [ -d "${HOME}/dotfolders" ]; then
        rm -rf "${HOME}/dotfolders"
    fi
    if [ "${OS}" = "Linux" ]; then
        systemctl --user enable emacsd ; systemctl --user status emacsd.service
    fi
    echo "<< reloading confs [end]"
}

# install_shells installs fish and zsh with homebrew, then the fish plugins.
install_shells() {
    echo "<< installing shells"
    brew install fish zsh || exit 1
    install_fish_plugins
    echo "<< installing shells [end]"
}

# install_fish_plugins installs oh-my-fish, fisher and their plugins.
# Skipped when oh-my-fish is already installed.
install_fish_plugins() {
    if [ -d "${HOME}/.local/share/omf" ]; then
        echo "<< oh-my-fish already installed, skipping fish plugins"
        return 0
    fi
    echo "<< installing fish plugins"
    curl -L https://get.oh-my.fish | fish
    fish -c 'omf install cbjohnson'
    fish -c 'omf install colored-man-pages'
    fish -c 'omf install grc'
    fish -c 'omf install license'
    fish -c 'omf install notify'
    fish -c 'omf install sudope'
    fish -c 'omf install z'
    wget https://gitlab.com/kyb/fish_ssh_agent/raw/master/functions/fish_ssh_agent.fish -P ~/.config/fish/functions/
    curl https://git.io/fisher --create-dirs -sLo ~/.config/fish/functions/fisher.fish
    fish -c 'fisher add franciscolourenco/done'
    fish -c 'fisher add edc/bass'
    echo "<< installing fish plugins [end]"
}

# android emulator: waydroid (linux only). waydroid needs a wayland compositor,
# so on xorg it runs inside a nested weston window via ~/.local/bin/waydroid-x11.
install_waydroid() {
    sudo apt-get install -y curl ca-certificates weston
    if ! apt-cache show waydroid >/dev/null 2>&1; then
        curl -s https://repo.waydro.id | sudo bash
    fi
    sudo apt-get update
    sudo apt-get install -y waydroid
    sudo waydroid init -s GAPPS

    mkdir -p "${HOME}/.local/bin"
    cat > "${HOME}/.local/bin/waydroid-x11" <<'EOF'
#!/bin/sh
# waydroid-x11 runs the waydroid UI inside a nested weston window on an xorg session.
SOCKET="waydroid-0"

weston --backend=x11-backend.so --socket="${SOCKET}" &
WESTON_PID=$!

i=0
while [ ! -S "${XDG_RUNTIME_DIR}/${SOCKET}" ]; do
    i=$((i + 1))
    if [ "${i}" -gt 50 ]; then
        echo "waydroid-x11: weston socket not ready after 5s" >&2
        kill "${WESTON_PID}" 2>/dev/null
        exit 1
    fi
    sleep 0.1
done

WAYLAND_DISPLAY="${SOCKET}" waydroid show-full-ui &
wait "${WESTON_PID}"
EOF
    chmod +x "${HOME}/.local/bin/waydroid-x11"
}

# install_desktop_linux installs linux-only desktop apps and infra: gpaste, firefox,
# docker engine, virtualbox/vagrant and the keylock indicator.
install_desktop_linux() {
    # clipboard history for gnome and derivatives
    sudo apt-get install -y libgpaste-dev

    # firefox from mozilla's apt repo (ubuntu's own "firefox" package only installs the snap)
    sudo install -d -m 0755 /etc/apt/keyrings
    curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg \
        | sudo tee /etc/apt/keyrings/packages.mozilla.org.asc >/dev/null \
        || { echo "<< mozilla signing key download failed" >&2; exit 1; }
    echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
        | sudo tee /etc/apt/sources.list.d/mozilla.list >/dev/null
    printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' \
        | sudo tee /etc/apt/preferences.d/mozilla >/dev/null
    sudo apt-get update
    sudo apt-get install -y firefox || { echo "<< firefox install failed" >&2; exit 1; }

    # docker
    if ! command -v docker >/dev/null 2>&1; then
        echo "<< installing docker"
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo apt-key add -
        sudo su -c "echo \"deb [arch=amd64] https://download.docker.com/linux/ubuntu $(. /etc/os-release; echo "$UBUNTU_CODENAME") stable\" > \
                   /etc/apt/sources.list.d/docker-releases.list"
        sudo apt-get update ; sudo apt-get install -y docker-ce docker-compose-plugin
        sudo gpasswd -a "${USER_NAME}" docker
        echo "<< installing docker [end]"
    fi

    # vagrant
    if ! command -v vagrant >/dev/null 2>&1; then
        echo "<< installing vagrant"
        sudo apt-get install -y \
         virtualbox virtualbox-ext-pack virtualbox-dkms virtualbox-guest-x11 virtualbox-guest-source virtualbox-guest-utils virtualbox-qt
        # vagrant from hashicorp's apt repo (homebrew only ships vagrant as a macos cask)
        curl -fsSL https://apt.releases.hashicorp.com/gpg \
            | sudo gpg --dearmor --yes -o /usr/share/keyrings/hashicorp-archive-keyring.gpg \
            || { echo "<< hashicorp signing key download failed" >&2; exit 1; }
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(. /etc/os-release; echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") main" \
            | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
        sudo apt-get update
        sudo apt-get install -y vagrant || { echo "<< vagrant install failed" >&2; exit 1; }
        echo "<< installing vagrant [end]"
    fi

    # keylock indicator
    sudo add-apt-repository ppa:tsbarnes/indicator-keylock
    sudo apt-get install -y indicator-keylock
}

# cleanup_linux removes orphaned apt packages and cached downloads.
cleanup_linux() {
    echo "<< cleaning and removing old packages "
    sudo apt-get autoremove -y
    sudo apt-get autoclean -y
    echo "<< cleaning and removing old packages [end]"
}

case "${OS}" in
    Linux)  install_apt_linux ;;
    Darwin) ;;
    *)      echo "<< unsupported OS: ${OS}" >&2; exit 1 ;;
esac

install_brew
install_brew_packages
install_runtimes
install_node_globals
sync_dotfiles
install_shells

if [ "${OS}" = "Linux" ]; then
    install_waydroid
    install_desktop_linux
    cleanup_linux
fi
