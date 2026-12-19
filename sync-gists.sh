#!/bin/bash
#
# sync-gists.sh syncs dotfiles between $HOME and the gist submodules: --push copies
# home -> gist and pushes; --pull updates each gist to its latest commit and copies gist -> home.
# Only files already tracked in a gist are considered. dotfolders/.ssh is never synced.
#
# usage: ./sync-gists.sh          # dry run: list files that differ, change nothing
#        ./sync-gists.sh --push   # copy, commit and push each changed gist
#        ./sync-gists.sh --pull   # update gists, overwrite home copies (old ones kept as <file>.bak)
#
DIR="$(cd "$(dirname "$0")" && pwd)"
MODE=dry    # dry | push | pull
EXCLUDED="dotfolders/.ssh"
COMMIT_MSG="chore: sync dotfiles from home"

# usage prints how to call this script.
usage() {
    echo "usage: $0 [--push | --pull]"
}

# home_dir_for prints the $HOME directory a submodule mirrors:
# dotfiles -> $HOME, dotfolders/<path> -> $HOME/<path>. Returns 1 for anything else.
home_dir_for() {
    case "$1" in
        dotfiles)     echo "${HOME}" ;;
        dotfolders/*) echo "${HOME}/${1#dotfolders/}" ;;
        *)            return 1 ;;
    esac
}

# push_submodule commits the copied files in one submodule and pushes them to the
# gist's default branch. Refuses when the gist has commits the local clone lacks.
push_submodule() {
    local sub="$1" branch
    git -C "${sub}" fetch --quiet origin || { echo "<< fetch failed: ${sub}" >&2; exit 1; }
    branch="$(git -C "${sub}" rev-parse --abbrev-ref origin/HEAD)" \
        || { echo "<< no default branch for ${sub}" >&2; exit 1; }
    branch="${branch#origin/}"
    if ! git -C "${sub}" merge-base --is-ancestor "origin/${branch}" HEAD; then
        echo "<< ${sub}: gist has newer commits; run 'git submodule update --remote ${sub}' first" >&2
        exit 1
    fi
    git -C "${sub}" add -u || exit 1
    git -C "${sub}" commit --quiet -m "${COMMIT_MSG}" || { echo "<< commit failed: ${sub}" >&2; exit 1; }
    git -C "${sub}" push --quiet origin "HEAD:refs/heads/${branch}" \
        || { echo "<< push failed: ${sub}" >&2; exit 1; }
    echo "   pushed ${sub} -> ${branch}"
}

# update_submodule moves one submodule to its gist's latest commit. Refuses when the
# submodule has uncommitted edits, so changes not yet pushed are never thrown away.
update_submodule() {
    local sub="$1" dirty
    dirty="$(git -C "${sub}" status --porcelain)" || { echo "<< status failed: ${sub}" >&2; exit 1; }
    if [ -n "${dirty}" ]; then
        echo "<< ${sub}: has uncommitted changes; push or discard them first" >&2
        exit 1
    fi
    git submodule update --quiet --remote -- "${sub}" \
        || { echo "<< update failed: ${sub}" >&2; exit 1; }
}

# pull_file copies one file from a submodule ($1) to $HOME ($2), creating parent
# directories and saving an existing home copy as <file>.bak first.
pull_file() {
    local src="$1" dest="$2"
    mkdir -p "$(dirname "${dest}")" || return 1
    if [ -f "${dest}" ]; then
        cp -p "${dest}" "${dest}.bak" || return 1
        echo "   backup: ${dest}.bak"
    fi
    cp "${src}" "${dest}"
}

# sync_submodule compares each tracked file of one submodule with its copy in $HOME,
# prints the ones that differ and, in push or pull mode, copies them over.
sync_submodule() {
    local sub="$1" home_dir file changed=0 arrow="<-"
    if [ "${sub}" = "${EXCLUDED}" ]; then
        echo "-- ${sub}: skipped (may contain private keys)"
        return 0
    fi
    home_dir="$(home_dir_for "${sub}")" || { echo "-- ${sub}: skipped (unknown layout)"; return 0; }
    if [ ! -e "${sub}/.git" ]; then
        echo "-- ${sub}: skipped (not initialized; run git submodule update --init)"
        return 0
    fi
    if [ "${MODE}" = pull ]; then
        update_submodule "${sub}"
        arrow="->"
    fi
    echo "-- ${sub} ${arrow} ${home_dir}"
    while IFS= read -r file; do
        if [ ! -f "${home_dir}/${file}" ]; then
            echo "   not in home: ${file}"
            [ "${MODE}" = pull ] || continue
        elif cmp -s "${home_dir}/${file}" "${sub}/${file}"; then
            continue
        else
            echo "   changed: ${file}"
            changed=1
        fi
        case "${MODE}" in
            push) cp "${home_dir}/${file}" "${sub}/${file}" \
                      || { echo "<< copy failed: ${file}" >&2; exit 1; } ;;
            pull) pull_file "${sub}/${file}" "${home_dir}/${file}" \
                      || { echo "<< copy failed: ${file}" >&2; exit 1; } ;;
        esac
    done < <(git -C "${sub}" ls-files)
    if [ "${MODE}" = push ] && [ "${changed}" -eq 1 ]; then
        push_submodule "${sub}"
    fi
}

case "${1:-}" in
    "")        ;;
    --push)    MODE=push ;;
    --pull)    MODE=pull ;;
    -h|--help) usage; exit 0 ;;
    *)         usage >&2; exit 1 ;;
esac

cd "${DIR}" || exit 1
while IFS= read -r sub; do
    sync_submodule "${sub}"
done < <(git config -f .gitmodules --get-regexp '\.path$' | awk '{print $2}' | sort -u)

case "${MODE}" in
    push|pull) echo "<< done. Record the new gist versions here with: git add dotfiles dotfolders && git commit" ;;
    dry)       echo "<< dry run: nothing changed. Re-run with --push (home -> gist) or --pull (gist -> home)." ;;
esac
