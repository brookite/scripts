#!/usr/bin/env bash
# Install, remove, reinstall, or replace agent skills.
# Usage: skills.sh SCOPE [MODE] [--file LIST | SKILL ...]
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
  ./skills.sh SCOPE [MODE] --file SKILL_LIST
  ./skills.sh SCOPE [MODE] SKILL [SKILL ...]

Scopes:
  local                 Install skills in the current project.
  global                Install skills in the user-wide scope.

Modes:
  (none)                Install the specified skills (default).
  --uninstall           Remove the specified installed skills.
  --reinstall           Remove the specified skills, then install them again.
  --clean               Remove every managed skill in SCOPE, then install the specified skills.

Skill format:
  SOURCE
  SOURCE:skill-a,skill-b
  ./PATH or ../PATH (in a --file list) resolves relative to that list file.

For --uninstall, an unqualified entry is treated as an installed skill name.
An entry with SOURCE:skill-a,skill-b removes the named skills. If an
unqualified entry is also a known source, all currently installed skills from
that source are removed.

Examples:
  ./skills.sh global --file skills.txt
  ./skills.sh global owner/repository:skill-a,skill-b
  ./skills.sh local --uninstall skill-a skill-b
  ./skills.sh global --reinstall owner/repository:skill-a
  ./skills.sh local --clean --file skills.txt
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
    local -a add_scope_args

    if [[ "$scope" == "global" ]]; then
        add_scope_args=("--global")
    else
        add_scope_args=()
    fi

    parse_entry "$entry"

    if [ -n "$SKILL" ]; then
        echo "Installing '$SKILL' from '$SOURCE'..."
        "${CMD_BASE[@]}" add "$SOURCE" "${add_scope_args[@]}" --skill "${SKILL_NAMES[@]}" "${AGENT_ARGS[@]}" -y
    else
        echo "Installing all skills from '$SOURCE'..."
        "${CMD_BASE[@]}" add "$SOURCE" "${add_scope_args[@]}" --skill "*" "${AGENT_ARGS[@]}" -y
    fi
}

scope_args() {
    if [[ "$1" == "global" ]]; then
        printf '%s\n' "--global"
    else
        printf '%s\n' "--project"
    fi
}

get_source_skill_names() {
    local source="$1"
    local scope="$2"
    local list_scope_arg

    list_scope_arg="$(scope_args "$scope")"
    "${CMD_BASE[@]}" list "$list_scope_arg" --json "${AGENT_ARGS[@]}" 2>/dev/null |
        node -e '
const source = process.argv[1];
const normalize = (value) => String(value || "")
  .replace(/^git@github\.com:/i, "")
  .replace(/^https?:\/\/github\.com\//i, "")
  .replace(/\.git\/?$/i, "")
  .replace(/\/$/, "");
const expected = normalize(source);
let skills;
try {
  skills = JSON.parse(require("fs").readFileSync(0, "utf8"));
} catch {
  process.exit(0);
}
for (const skill of skills) {
  if ([skill.source, skill.sourceUrl].some((candidate) => normalize(candidate) === expected)) {
    console.log(skill.name);
  }
}
' "$source"
}

get_scope_skill_names() {
    local scope="$1"
    local list_scope_arg

    list_scope_arg="$(scope_args "$scope")"
    "${CMD_BASE[@]}" list "$list_scope_arg" --json "${AGENT_ARGS[@]}" 2>/dev/null |
        node -e '
let skills;
try {
  skills = JSON.parse(require("fs").readFileSync(0, "utf8"));
} catch {
  process.exit(0);
}
for (const skill of skills) {
  console.log(skill.name);
}
'
}

remove_skill_names() {
    local scope="$1"
    shift
    local -a remove_scope_args

    (( $# > 0 )) || return
    if [[ "$scope" == "global" ]]; then
        remove_scope_args=("--global")
    else
        remove_scope_args=()
    fi

    echo "Removing: $*"
    "${CMD_BASE[@]}" remove "${remove_scope_args[@]}" --skill "$@" "${AGENT_ARGS[@]}" -y
}

uninstall_entry() {
    local entry="$1"
    local scope="$2"
    local -a source_skill_names=()

    parse_entry "$entry"
    if [[ -n "$SKILL" ]]; then
        remove_skill_names "$scope" "${SKILL_NAMES[@]}"
        return
    fi

    while IFS= read -r skill_name; do
        [[ -n "$skill_name" ]] && source_skill_names+=("$skill_name")
    done < <(get_source_skill_names "$SOURCE" "$scope")
    if (( ${#source_skill_names[@]} > 0 )); then
        remove_skill_names "$scope" "${source_skill_names[@]}"
    else
        remove_skill_names "$scope" "$SOURCE"
    fi
}

clean_scope() {
    local scope="$1"
    local -a installed_skill_names=()

    echo "Removing all skills from $scope scope..."
    while IFS= read -r skill_name; do
        [[ -n "$skill_name" ]] && installed_skill_names+=("$skill_name")
    done < <(get_scope_skill_names "$scope")

    if (( ${#installed_skill_names[@]} == 0 )); then
        echo "No installed skills found in $scope scope."
        return
    fi

    remove_skill_names "$scope" "${installed_skill_names[@]}"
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
    local scope="${1:-}"
    local mode="install"
    local list_file=""
    local argument
    SKILL_ENTRIES=()
    AGENT_ARGS=()
    if (( ${#TARGET_AGENTS[@]} > 0 )); then
        AGENT_ARGS=("-a" "${TARGET_AGENTS[@]}")
    fi

    case "$scope" in
        global|local)
            shift
            ;;
        -h|--help|help)
            show_usage
            exit 0
            ;;
        *)
            fail_usage "Unknown scope: ${scope:-<missing>}"
            ;;
    esac

    while (( $# > 0 )); do
        argument="$1"
        shift
        case "$argument" in
            --uninstall|--reinstall|--clean)
                [[ "$mode" == "install" ]] || fail_usage "Only one mode may be specified"
                mode="${argument#--}"
                ;;
            --file)
                [[ -z "$list_file" ]] || fail_usage "--file may only be specified once"
                (( $# > 0 )) || fail_usage "--file requires a skill list path"
                list_file="$1"
                shift
                ;;
            --)
                (( $# > 0 )) && SKILL_ENTRIES+=("$@")
                break
                ;;
            -*)
                fail_usage "Unknown option: $argument"
                ;;
            *)
                SKILL_ENTRIES+=("$argument")
                ;;
        esac
    done

    if [[ -n "$list_file" ]]; then
        (( ${#SKILL_ENTRIES[@]} == 0 )) || fail_usage "Use either --file or manual skill entries, not both"
        read_skill_list "$list_file"
    fi

    (( ${#SKILL_ENTRIES[@]} > 0 )) || fail_usage "No skill entries were provided"
    echo "Skill scope: $scope"
    case "$mode" in
        install)
            for entry in "${SKILL_ENTRIES[@]}"; do
                install_entry "$entry" "$scope"
            done
            ;;
        uninstall)
            for entry in "${SKILL_ENTRIES[@]}"; do
                uninstall_entry "$entry" "$scope"
            done
            ;;
        reinstall)
            for entry in "${SKILL_ENTRIES[@]}"; do
                uninstall_entry "$entry" "$scope"
                install_entry "$entry" "$scope"
            done
            ;;
        clean)
            clean_scope "$scope"
            for entry in "${SKILL_ENTRIES[@]}"; do
                install_entry "$entry" "$scope"
            done
            ;;
    esac
    echo "All tasks completed."
}

main "$@"
