#!/usr/bin/env bash
# Classify local or remote Git branches relative to a target branch.
# Usage: abandoned_branches.sh REPOSITORY [--branch NAME] [--remote [REMOTE]]
# Run with --help for branch resolution rules and additional options.

set -euo pipefail

usage() {
    cat <<EOF
Usage:
  $0 <repo_path> [--branch <branch>] [--remote [remote_name]] [--no-fetch]

Examples:
  $0 /home/user/repo --branch dev --remote origin
  $0 /home/user/repo --branch dev --remote
  $0 /home/user/repo

Meaning:
  no --remote       check local branches
  --remote origin   check branches from remote origin
  --remote          check branches from all remotes

Options:
  --branch <branch> target branch; if omitted, tries origin/HEAD, main, master
  --no-fetch        do not fetch/prune before checking remote branches
EOF
}

REPO=""
TARGET_BRANCH=""
USE_REMOTE=0
REMOTE_NAME=""
DO_FETCH=1

while [[ $# -gt 0 ]]; do
    case "$1" in
        --branch)
            [[ $# -ge 2 ]] || { echo "Error: --branch requires value" >&2; exit 1; }
            TARGET_BRANCH="$2"
            shift 2
            ;;
        --remote)
            USE_REMOTE=1

            if [[ $# -ge 2 && "${2:0:1}" != "-" ]]; then
                REMOTE_NAME="$2"
                shift 2
            else
                REMOTE_NAME=""
                shift
            fi
            ;;
        --no-fetch)
            DO_FETCH=0
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Error: unknown option $1" >&2
            usage
            exit 1
            ;;
        *)
            if [[ -z "$REPO" ]]; then
                REPO="$1"
                shift
            else
                echo "Error: unexpected argument $1" >&2
                usage
                exit 1
            fi
            ;;
    esac
done

[[ -n "$REPO" ]] || { usage; exit 1; }
[[ -d "$REPO/.git" ]] || { echo "Error: not a git repository: $REPO" >&2; exit 1; }

cd "$REPO"

resolve_target_branch() {
    local branch="$1"

    if [[ -n "$branch" ]]; then
        if git show-ref --verify --quiet "refs/heads/$branch"; then
            echo "$branch"
            return 0
        fi

        if [[ "$USE_REMOTE" -eq 1 && -n "$REMOTE_NAME" ]] &&
           git show-ref --verify --quiet "refs/remotes/$REMOTE_NAME/$branch"; then
            echo "$REMOTE_NAME/$branch"
            return 0
        fi

        if [[ "$USE_REMOTE" -eq 1 && -z "$REMOTE_NAME" ]]; then
            local found
            found="$(git for-each-ref --format='%(refname:short)' "refs/remotes/*/$branch" | head -n 1 || true)"
            if [[ -n "$found" ]]; then
                echo "$found"
                return 0
            fi
        fi

        if git rev-parse --verify --quiet "$branch^{commit}" >/dev/null; then
            echo "$branch"
            return 0
        fi

        echo "Error: target branch not found: $branch" >&2
        exit 1
    fi

    if git symbolic-ref --quiet --short refs/remotes/origin/HEAD >/dev/null; then
        git symbolic-ref --quiet --short refs/remotes/origin/HEAD
        return 0
    fi

    if git show-ref --verify --quiet refs/heads/main; then
        echo "main"
        return 0
    fi

    if git show-ref --verify --quiet refs/heads/master; then
        echo "master"
        return 0
    fi

    echo "Error: cannot determine default branch. Use --branch <branch>" >&2
    exit 1
}

if [[ "$USE_REMOTE" -eq 1 && "$DO_FETCH" -eq 1 ]]; then
    if [[ -n "$REMOTE_NAME" ]]; then
        git fetch --prune --quiet "$REMOTE_NAME"
    else
        git fetch --all --prune --quiet
    fi
fi

TARGET_REF="$(resolve_target_branch "$TARGET_BRANCH")"

echo "Repository: $REPO"
echo "Target:     $TARGET_REF"
echo

if [[ "$USE_REMOTE" -eq 1 ]]; then
    if [[ -n "$REMOTE_NAME" ]]; then
        BRANCHES="$(git for-each-ref --format='%(refname:short)' "refs/remotes/$REMOTE_NAME" | grep -v '/HEAD$' || true)"
    else
        BRANCHES="$(git for-each-ref --format='%(refname:short)' refs/remotes | grep -v '/HEAD$' || true)"
    fi
else
    BRANCHES="$(git for-each-ref --format='%(refname:short)' refs/heads || true)"
fi

printf "%-18s %s\n" "STATUS" "BRANCH"
printf "%-18s %s\n" "------" "------"

MERGED_BRANCHES=()
PATCH_EQUIVALENT_BRANCHES=()
NOT_MERGED_BRANCHES=()

while IFS= read -r BRANCH; do
    [[ -n "$BRANCH" ]] || continue
    [[ "$BRANCH" == "$TARGET_REF" ]] && continue

    if git merge-base --is-ancestor "$BRANCH" "$TARGET_REF"; then
        MERGED_BRANCHES+=("$BRANCH")
        continue
    fi

    if ! git cherry "$TARGET_REF" "$BRANCH" | grep -q '^+'; then
        PATCH_EQUIVALENT_BRANCHES+=("$BRANCH")
        continue
    fi

    NOT_MERGED_BRANCHES+=("$BRANCH")
done <<< "$BRANCHES"

for BRANCH in "${MERGED_BRANCHES[@]}"; do
    printf "%-18s %s\n" "merged" "$BRANCH"
done

for BRANCH in "${PATCH_EQUIVALENT_BRANCHES[@]}"; do
    printf "%-18s %s\n" "patch-equivalent" "$BRANCH"
done

for BRANCH in "${NOT_MERGED_BRANCHES[@]}"; do
    printf "%-18s %s\n" "not-merged" "$BRANCH"
done
