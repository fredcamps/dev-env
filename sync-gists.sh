#!/bin/bash
#
# sync-gists.sh copies dotfiles from $HOME back into the gist submodules and,
# with --push, commits and pushes each gist that changed.
# Only files already tracked in a gist are considered. dotfolders/.ssh is never synced.
#
# usage: ./sync-gists.sh          # dry run: list files that differ, change nothing
#        ./sync-gists.sh --push   # copy, commit and push each changed gist
#
DIR="$(cd "$(dirname "$0")" && pwd)"
PUSH=0
EXCLUDED="dotfolders/.ssh"
COMMIT_MSG="chore: sync dotfiles from home"

# usage prints how to call this script.
usage() {
    echo "usage: $0 [--push]"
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

# sync_submodule compares each tracked file of one submodule with its copy in $HOME,
# prints the ones that differ and, when PUSH=1, copies them in and pushes.
sync_submodule() {
    local sub="$1" home_dir file changed=0
    if [ "${sub}" = "${EXCLUDED}" ]; then
        echo "-- ${sub}: skipped (may contain private keys)"
        return 0
    fi
    home_dir="$(home_dir_for "${sub}")" || { echo "-- ${sub}: skipped (unknown layout)"; return 0; }
    if [ ! -e "${sub}/.git" ]; then
        echo "-- ${sub}: skipped (not initialized; run git submodule update --init)"
        return 0
    fi
    echo "-- ${sub} <- ${home_dir}"
    while IFS= read -r file; do
        if [ ! -f "${home_dir}/${file}" ]; then
            echo "   not in home: ${file}"
            continue
        fi
        cmp -s "${home_dir}/${file}" "${sub}/${file}" && continue
        echo "   changed: ${file}"
        changed=1
        if [ "${PUSH}" -eq 1 ]; then
            cp "${home_dir}/${file}" "${sub}/${file}" || { echo "<< copy failed: ${file}" >&2; exit 1; }
        fi
    done < <(git -C "${sub}" ls-files)
    if [ "${PUSH}" -eq 1 ] && [ "${changed}" -eq 1 ]; then
        push_submodule "${sub}"
    fi
}

case "${1:-}" in
    "")        ;;
    --push)    PUSH=1 ;;
    -h|--help) usage; exit 0 ;;
    *)         usage >&2; exit 1 ;;
esac

cd "${DIR}" || exit 1
while IFS= read -r sub; do
    sync_submodule "${sub}"
done < <(git config -f .gitmodules --get-regexp '\.path$' | awk '{print $2}' | sort -u)

if [ "${PUSH}" -eq 1 ]; then
    echo "<< done. Record the new gist versions here with: git add dotfiles dotfolders && git commit"
else
    echo "<< dry run: nothing changed. Re-run with --push to copy, commit and push."
fi
