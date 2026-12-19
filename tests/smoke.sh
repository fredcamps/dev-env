#!/bin/bash
#
# smoke.sh runs install.sh and sync-gists.sh end to end without side effects:
# install.sh runs against stub commands (sudo, apt-get, brew, asdf, git, ...) in a
# throwaway $HOME, and sync-gists.sh runs against local bare repos standing in for gists.
# Nothing touches the real $HOME, package managers, gists or the network.
#
# usage: tests/smoke.sh
#
REPO="${REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
PASSES=0
FAILS=0

# check runs a command and records it as a passed or failed test named by $1.
check() {
    local desc="$1"
    shift
    if "$@"; then
        PASSES=$((PASSES + 1))
        echo "ok   - ${desc}"
    else
        FAILS=$((FAILS + 1))
        echo "FAIL - ${desc}"
    fi
}

# logged succeeds when a line of the calls log $2 starts with the text $1.
logged() {
    awk -v p="$1" 'index($0, p) == 1 { found = 1 } END { exit !found }' "$2"
}

# not_logged succeeds when no line of the calls log $2 contains the text $1.
not_logged() {
    ! grep -qF -- "$1" "$2"
}

# logged_before succeeds when the first line starting with $1 comes before the
# first line starting with $2 in log $3.
logged_before() {
    awk -v a="$1" -v b="$2" '
        !ia && index($0, a) == 1 { ia = NR }
        !ib && index($0, b) == 1 { ib = NR }
        END { exit !(ia && ib && ia < ib) }' "$3"
}

# not_in_gist succeeds when bare repo $1 has no file $2 on master.
not_in_gist() {
    ! git -C "$1" cat-file -e "master:$2" 2>/dev/null
}

# make_stubs writes logging stand-ins for every command install.sh uses that has
# side effects. Each stub appends "name args" to $CALLS and exits 0.
# shellcheck disable=SC2016  # stubs must contain literal $vars, expanded when they run
make_stubs() {
    local dir="$1" name
    mkdir -p "${dir}"
    for name in sudo apt-get brew git rsync npm systemctl fish wget gpg xcode-select; do
        printf '#!/bin/sh\necho "%s $*" >> "$CALLS"\n' "${name}" > "${dir}/${name}"
    done
    # uname reports the OS under test
    printf '#!/bin/sh\necho "${FAKE_OS}"\n' > "${dir}/uname"
    # apt-cache: waydroid is not in the distro repos, so the repo setup path runs
    printf '#!/bin/sh\necho "apt-cache $*" >> "$CALLS"\nexit 1\n' > "${dir}/apt-cache"
    printf '#!/bin/sh\necho amd64\n' > "${dir}/dpkg"
    # curl: fake nodejs release index, empty output for everything else
    cat > "${dir}/curl" <<'EOF'
#!/bin/sh
echo "curl $*" >> "$CALLS"
case "$*" in
    *nodejs.org*) echo '[{"version":"v27.1.0","lts":false},{"version":"v26.15.1","lts":"Krypton"},{"version":"v24.9.0","lts":"Jod"}]' ;;
esac
EOF
    # asdf: no plugins yet; "list all" mixes stable, rc, free-threaded and openjdk builds
    cat > "${dir}/asdf" <<'EOF'
#!/bin/sh
echo "asdf $*" >> "$CALLS"
case "$1 $2" in
    "plugin list") ;;
    "list all") printf '%s\n' 1.2.0 1.9.0 1.10.0 1.11.0rc1 1.10.1t \
                    openjdk-21 openjdk-25 openjdk-25.0.1 openjdk-26-ea ;;
esac
EOF
    chmod +x "${dir}"/*
}

# run_install runs install.sh with stubs first on PATH, a throwaway HOME and the
# given fake OS. Prints the exit code; the calls log goes to $2.
run_install() {
    local os="$1" calls="$2" home="$3" stubs="${WORK}/stubs"
    mkdir -p "${home}" "${WORK}/cwd"
    : > "${calls}"
    (
        cd "${WORK}/cwd" || exit 1
        # env -i: no variables leak in from the caller (e.g. a real ASDF_DATA_DIR)
        env -i HOME="${home}" PATH="${stubs}:/usr/bin:/bin" FAKE_OS="${os}" CALLS="${calls}" \
            bash "${REPO}/install.sh" > "${calls}.out" 2>&1
    )
    echo $?
}

echo "# install.sh"
make_stubs "${WORK}/stubs"

L="${WORK}/linux.calls"
status="$(run_install Linux "${L}" "${WORK}/home-linux")"
check "linux: exits 0" [ "${status}" -eq 0 ]
check "linux: installs apt packages" logged "sudo apt-get install -y build-essential" "${L}"
check "linux: runs brew bundle on the Brewfile in the current dir" grep -q "^brew bundle --file=.*/cwd/Brewfile$" "${L}"
check "linux: apt runs before brew bundle" logged_before "sudo apt-get install -y build-essential" "brew bundle" "${L}"
check "linux: brew bundle runs before asdf" logged_before "brew bundle" "asdf plugin add" "${L}"
check "linux: picks newest plain x.y.z (sort -V, skips rc/t)" logged "asdf install python 1.10.0" "${L}"
check "linux: picks newest openjdk GA build" logged "asdf install java openjdk-25.0.1" "${L}"
check "linux: picks newest nodejs LTS" logged "asdf install nodejs 26.15.1" "${L}"
check "linux: installs terraform with asdf" logged "asdf set -u terraform 1.10.0" "${L}"
check "linux: installs kubectl with asdf" logged "asdf set -u kubectl 1.10.0" "${L}"
check "linux: installs typescript into asdf node" logged "npm install -g typescript" "${L}"
check "linux: reshims nodejs" logged "asdf reshim nodejs" "${L}"
check "linux: installs zsh" grep -q "^brew install .*zsh" "${L}"
check "linux: installs waydroid" logged "sudo waydroid init -s GAPPS" "${L}"
check "linux: writes waydroid-x11 launcher" test -x "${WORK}/home-linux/.local/bin/waydroid-x11"
check "linux: installs firefox from apt" logged "sudo apt-get install -y firefox" "${L}"
check "linux: installs vagrant from apt" logged "sudo apt-get install -y vagrant" "${L}"
check "linux: does not install brave" not_logged "brave" "${L}"
check "linux: cleans up apt" logged "sudo apt-get autoremove -y" "${L}"

D="${WORK}/darwin.calls"
status="$(run_install Darwin "${D}" "${WORK}/home-darwin")"
check "macos: exits 0" [ "${status}" -eq 0 ]
check "macos: checks xcode command line tools" logged "xcode-select -p" "${D}"
check "macos: runs brew bundle" logged "brew bundle" "${D}"
check "macos: never calls apt" not_logged "apt-get" "${D}"
check "macos: never installs waydroid" not_logged "waydroid" "${D}"
check "macos: installs runtimes with asdf" logged "asdf install ruby 1.10.0" "${D}"
check "macos: no systemd" not_logged "systemctl" "${D}"

B="${WORK}/bsd.calls"
status="$(run_install FreeBSD "${B}" "${WORK}/home-bsd")"
check "other os: exits non-zero" [ "${status}" -ne 0 ]
check "other os: says unsupported" grep -q "unsupported OS: FreeBSD" "${B}.out"
check "other os: installs nothing" not_logged "brew" "${B}"

echo "# sync-gists.sh"
# isolate git from the real user config; allow file:// submodules for the fake gists
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="${WORK}/gitconfig"
git config --file "${GIT_CONFIG_GLOBAL}" user.name "smoke test"
git config --file "${GIT_CONFIG_GLOBAL}" user.email "smoke@example.invalid"
git config --file "${GIT_CONFIG_GLOBAL}" protocol.file.allow always
git config --file "${GIT_CONFIG_GLOBAL}" init.defaultBranch master

# make_gist creates a bare repo $1 seeded with the files named in $2.. (content "orig <name>").
make_gist() {
    local bare="$1" seed="${WORK}/seed-$$-${RANDOM}" f
    shift
    git init --quiet --bare "${bare}"
    git init --quiet "${seed}"
    for f in "$@"; do echo "orig ${f}" > "${seed}/${f}"; done
    git -C "${seed}" add -A && git -C "${seed}" commit --quiet -m init
    git -C "${seed}" push --quiet "${bare}" HEAD:master
}

# commits prints the number of commits on master in bare repo $1.
commits() {
    git -C "$1" rev-list --count master
}

G="${WORK}/gists"
S="${WORK}/super"
H="${WORK}/home-sync"
make_gist "${G}/dotfiles.git" .tmux.conf .zshrc
make_gist "${G}/ssh.git" id_rsa
git init --quiet "${S}"
git -C "${S}" submodule --quiet add "${G}/dotfiles.git" dotfiles
git -C "${S}" submodule --quiet add "${G}/ssh.git" dotfolders/.ssh
cp "${REPO}/sync-gists.sh" "${S}/" 2>/dev/null
mkdir -p "${H}/.ssh"
echo "edited tmux" > "${H}/.tmux.conf"          # differs from the gist
echo "orig .zshrc" > "${H}/.zshrc"             # same as the gist
echo "not in gist" > "${H}/.newfile"           # not tracked by the gist
echo "PRIVATE KEY" > "${H}/.ssh/id_rsa"        # must never be uploaded

out="$(HOME="${H}" bash "${S}/sync-gists.sh" 2>&1)"
check "dry run: exits 0" [ $? -eq 0 ]
check "dry run: lists changed tracked file" grep -q "changed: .tmux.conf" <<< "${out}"
check "dry run: ignores identical file" not_logged "changed: .zshrc" <(echo "${out}")
check "dry run: pushes nothing" [ "$(commits "${G}/dotfiles.git")" -eq 1 ]
check "dry run: leaves submodule unchanged" [ -z "$(git -C "${S}/dotfiles" status --porcelain)" ]
check "dry run: skips .ssh" grep -q "dotfolders/.ssh: skipped" <<< "${out}"

out="$(HOME="${H}" bash "${S}/sync-gists.sh" --push 2>&1)"
check "push: exits 0" [ $? -eq 0 ]
check "push: adds one commit to the gist" [ "$(commits "${G}/dotfiles.git")" -eq 2 ]
check "push: gist has home's content" [ "$(git -C "${G}/dotfiles.git" show master:.tmux.conf)" = "edited tmux" ]
check "push: does not add untracked home files" not_in_gist "${G}/dotfiles.git" .newfile
check "push: never touches the .ssh gist" [ "$(commits "${G}/ssh.git")" -eq 1 ]
check "push: .ssh gist keeps its content" [ "$(git -C "${G}/ssh.git" show master:id_rsa)" = "orig id_rsa" ]

HOME="${H}" bash "${S}/sync-gists.sh" --push > /dev/null 2>&1
check "push again with no changes: no new commit" [ "$(commits "${G}/dotfiles.git")" -eq 2 ]

other="${WORK}/other-clone"
git clone --quiet "${G}/dotfiles.git" "${other}"
echo "edited elsewhere" > "${other}/.zshrc"
git -C "${other}" commit --quiet -am "remote change" && git -C "${other}" push --quiet origin HEAD:master
echo "edited tmux again" > "${H}/.tmux.conf"
out="$(HOME="${H}" bash "${S}/sync-gists.sh" --push 2>&1)"
check "gist ahead: refuses to push" [ $? -ne 0 ]
check "gist ahead: explains why" grep -q "gist has newer commits" <<< "${out}"
check "gist ahead: gist unchanged" [ "$(commits "${G}/dotfiles.git")" -eq 3 ]

# the refused push above left home's .tmux.conf copied into the submodule, uncommitted
out="$(HOME="${H}" bash "${S}/sync-gists.sh" --pull 2>&1)"
check "pull with uncommitted gist edits: refuses" [ $? -ne 0 ]
check "pull with uncommitted gist edits: explains why" grep -q "uncommitted changes" <<< "${out}"
check "pull with uncommitted gist edits: home unchanged" [ "$(cat "${H}/.tmux.conf")" = "edited tmux again" ]

git -C "${S}/dotfiles" checkout --quiet -- .
rm "${H}/.zshrc"
out="$(HOME="${H}" bash "${S}/sync-gists.sh" --pull 2>&1)"
check "pull: exits 0" [ $? -eq 0 ]
check "pull: restores missing file from the gist's latest commit" [ "$(cat "${H}/.zshrc" 2>/dev/null)" = "edited elsewhere" ]
check "pull: overwrites changed home file" [ "$(cat "${H}/.tmux.conf")" = "edited tmux" ]
check "pull: backs up the overwritten home file" [ "$(cat "${H}/.tmux.conf.bak" 2>/dev/null)" = "edited tmux again" ]
check "pull: keeps home files the gist doesn't track" [ -f "${H}/.newfile" ]
check "pull: never touches .ssh" [ "$(cat "${H}/.ssh/id_rsa")" = "PRIVATE KEY" ]
check "pull: pushes nothing" [ "$(commits "${G}/dotfiles.git")" -eq 3 ]

echo "# ${PASSES} passed, ${FAILS} failed"
[ "${FAILS}" -eq 0 ]
