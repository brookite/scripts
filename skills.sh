#!/usr/bin/env bash
# Install agent skills globally from a list file or locally from arguments.
# Usage: skills.sh global --file LIST | skills.sh local SKILL [SKILL ...]
# Requires Node.js and the `npx skills` command. Run with --help for formats.

set -u

# Agents for which skills are installed. Leave empty to target every detected agent.
TARGET_AGENTS=(
    "codex"
    "claude-code"
    "opencode"
)

CMD_BASE=("npx" "-y" "skills")

show_usage() {
    cat <<'EOF'
Usage:
  ./skills.sh global --file SKILL_LIST
  ./skills.sh local SKILL [SKILL ...]

Skill format:
  SOURCE
  SOURCE:skill-a,skill-b
  ./PATH or ../PATH (in a --file list) resolves relative to that list file.

Commands:
  global --file FILE  Install each skill entry from FILE globally.
  local SKILL [...]   Install one or more skill entries in the current directory.
EOF
}

fail_usage() {
    echo "Error: $1" >&2
    show_usage >&2
    exit 1
}

parse_entry() {
    local entry="$1"
    local before_colon after_colon

    SOURCE="$entry"
    SKILL=""
    SKILL_NAMES=("*")

    if [[ "$entry" != *":"* ]]; then
        return
    fi

    before_colon="${entry%:*}"
    after_colon="${entry##*:}"

    # Keep URI schemes (for example, https://) and path separators intact.
    # Only the final colon before a skill list is treated as a delimiter.
    if [[ -n "$after_colon" && "$after_colon" != *"/"* && "$after_colon" != *"\\"* && ! "$after_colon" =~ ^[0-9]+$ ]]; then
        SOURCE="$before_colon"
        SKILL="$after_colon"
        SKILL_NAMES=()
        read -ra SKILL_NAMES <<< "${SKILL//,/ }"
    fi
}

install_entry() {
    local entry="$1"
    local scope="$2"
    local -a add_scope_args list_scope_args remove_scope_args
    local installed_skills

    if [[ "$scope" == "global" ]]; then
        add_scope_args=("--global")
        list_scope_args=("--global")
        remove_scope_args=("--global")
    else
        add_scope_args=()
        list_scope_args=("--project")
        remove_scope_args=()
    fi

    parse_entry "$entry"

    if [ -n "$SKILL" ]; then
        installed_skills=$("${CMD_BASE[@]}" list "${list_scope_args[@]}" 2>/dev/null || true)
        if grep -qw -- "$SKILL" <<< "$installed_skills"; then
            echo "Updating '$SKILL'..."
            "${CMD_BASE[@]}" remove "${remove_scope_args[@]}" "$SKILL" -y
        else
            echo "Installing '$SKILL' from '$SOURCE'..."
        fi
        "${CMD_BASE[@]}" add "$SOURCE" "${add_scope_args[@]}" --skill "${SKILL_NAMES[@]}" "${AGENT_ARGS[@]}" -y
    else
        echo "Installing all skills from '$SOURCE'..."
        "${CMD_BASE[@]}" add "$SOURCE" "${add_scope_args[@]}" --skill "*" "${AGENT_ARGS[@]}" -y
    fi
}

read_skill_list() {
    local list_file="$1"
    local list_dir line entry

    [[ -f "$list_file" ]] || fail_usage "Skill list file not found: $list_file"
    list_dir="$(cd "$(dirname "$list_file")" && pwd)"

    while IFS= read -r line || [[ -n "$line" ]]; do
        entry="${line%$'\r'}"
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        [[ -z "$entry" || "$entry" == \#* ]] && continue

        parse_entry "$entry"
        # Explicit relative paths are resolved from the list file's directory.
        if [[ "$SOURCE" == . || "$SOURCE" == .. || "$SOURCE" == ./* || "$SOURCE" == ../* ]]; then
            entry="$list_dir/$SOURCE"
            [[ -n "$SKILL" ]] && entry+=":$SKILL"
        fi
        SKILL_ENTRIES+=("$entry")
    done < "$list_file"
}

main() {
    local command="${1:-}"
    SKILL_ENTRIES=()
    AGENT_ARGS=()
    if (( ${#TARGET_AGENTS[@]} > 0 )); then
        AGENT_ARGS=("-a" "${TARGET_AGENTS[@]}")
    fi

    case "$command" in
        global)
            [[ $# -eq 3 && "$2" == "--file" ]] || fail_usage "'global' requires exactly: --file SKILL_LIST"
            read_skill_list "$3"
            ;;
        local)
            (( $# >= 2 )) || fail_usage "'local' requires at least one SKILL"
            SKILL_ENTRIES=("${@:2}")
            ;;
        -h|--help|help)
            show_usage
            exit 0
            ;;
        *)
            fail_usage "Unknown command: ${command:-<missing>}"
            ;;
    esac

    (( ${#SKILL_ENTRIES[@]} > 0 )) || fail_usage "No skill entries were provided"
    echo "Installation scope: $command"
    for entry in "${SKILL_ENTRIES[@]}"; do
        install_entry "$entry" "$command"
    done
    echo "All tasks completed."
}

main "$@"
