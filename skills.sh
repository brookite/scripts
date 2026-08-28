#!/usr/bin/env bash
# Install, list, remove, temporarily disable, or replace agent skills.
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
  ./skills.sh list [--enabled] [--disabled]
  ./skills.sh SCOPE list [--enabled] [--disabled]

Scopes:
  local                 Target skills in the current project.
  global                Target skills in the user-wide scope.

Commands:
  list                  Show installed enabled and disabled skills. Without a
                        scope, lists local skills.

Modes:
  (none)                Install the specified skills (default).
  --uninstall           Remove the specified installed skills.
  --reinstall           Remove the specified skills, then install them again.
  --clean               Remove every managed skill in SCOPE, then install the specified skills.
  --disable             Move the specified skills to reversible disabled storage.
  --enable              Restore skills previously disabled with --disable.
  --enabled             With list, show enabled skills only.
  --disabled            With list, show disabled skills only.

Skill format:
  SOURCE
  SOURCE:skill-a,skill-b
  ./PATH or ../PATH (in a --file list) resolves relative to that list file.

In a skill list, prefix an entry with -- to install it and then disable it:
  -- owner/repository:skill-a
The prefix only affects modes that install skills (the default, --reinstall,
and --clean).

For --uninstall, an unqualified entry is treated as an installed skill name.
An entry with SOURCE:skill-a,skill-b removes the named skills. If an
unqualified entry is also a known source, all currently installed skills from
that source are removed.

--disable uses the same entry format as --uninstall. Disabled skills are moved
to .agents/disabled-skills in the selected scope, together with their original
location, and can be restored by name with --enable. They are not reinstalled.

Examples:
  ./skills.sh global --file skills.txt
  ./skills.sh global owner/repository:skill-a,skill-b
  ./skills.sh local --uninstall skill-a skill-b
  ./skills.sh global --reinstall owner/repository:skill-a
  ./skills.sh local --clean --file skills.txt
  ./skills.sh global --disable skill-a skill-b
  ./skills.sh local --enable skill-a
  ./skills.sh list
  ./skills.sh global list --disabled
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

# `skills` has no reversible disable command. Keep disabled copies outside any
# active skills directory, preserving the original location so enable can put
# back copies installed for different agents (for example, .agents and .claude).
get_disabled_store() {
    local scope="$1"

    if [[ "$scope" == "global" ]]; then
        printf '%s\n' "${HOME}/.agents/disabled-skills"
    else
        printf '%s\n' "$PROJECT_DIR/.agents/disabled-skills"
    fi
}

hash_path() {
    if command -v sha256sum >/dev/null 2>&1; then
        printf '%s' "$1" | sha256sum | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        printf '%s' "$1" | shasum -a 256 | awk '{print $1}'
    else
        printf '%s' "$1" | cksum | awk '{print $1}'
    fi
}

get_skill_paths_by_name() {
    local scope="$1"
    local skill_name="$2"
    local root

    while IFS= read -r root; do
        [[ -d "$root" ]] || continue
        node -e '
const fs = require("fs");
const path = require("path");
const [root, expected] = process.argv.slice(1);
let entries;
try {
  entries = fs.readdirSync(root, { withFileTypes: true });
} catch {
  process.exit(0);
}
for (const entry of entries) {
  const skillPath = path.join(root, entry.name);
  try {
    if (!fs.statSync(skillPath).isDirectory()) continue;
  } catch {
    continue;
  }
  let text;
  try {
    text = fs.readFileSync(path.join(skillPath, "SKILL.md"), "utf8");
  } catch {
    continue;
  }
  if (entry.name === expected) {
    console.log(skillPath);
    continue;
  }
  const frontmatter = text.match(/^---\s*\r?\n([\s\S]*?)\r?\n---/);
  const match = frontmatter?.[1].match(/^name:\s*(.*?)\s*$/m);
  let name = match?.[1];
  if (name && ((name.startsWith(String.fromCharCode(34)) && name.endsWith(String.fromCharCode(34))) || (name.charCodeAt(0) === 39 && name.charCodeAt(name.length - 1) === 39))) {
    name = name.slice(1, -1);
  }
  if (name === expected) console.log(skillPath);
}
' "$root" "$skill_name"
    done < <(get_active_skill_roots "$scope")
}

get_active_skill_roots() {
    local scope="$1"
    local agent
    local claude_home

    claude_home="${CLAUDE_CONFIG_DIR:-${HOME}/.claude}"
    for agent in "${TARGET_AGENTS[@]}"; do
        case "$agent:$scope" in
            codex:local|opencode:local)
                printf '%s\n' "$PROJECT_DIR/.agents/skills"
                ;;
            claude-code:local)
                printf '%s\n' "$PROJECT_DIR/.claude/skills"
                ;;
            codex:global|opencode:global)
                printf '%s\n' "${HOME}/.agents/skills"
                ;;
            claude-code:global)
                printf '%s\n' "$claude_home/skills"
                ;;
        esac
    done | sort -u
}

is_active_skill_path_for_scope() {
    local scope="$1"
    local skill_path="$2"
    local root

    while IFS= read -r root; do
        [[ "$skill_path" == "$root"/* ]] && return 0
    done < <(get_active_skill_roots "$scope")
    return 1
}

stored_skill_matches() {
    local skill_dir="$1"
    local expected_name="$2"

    [[ -f "$skill_dir/SKILL.md" ]] || return 1
    [[ "$(basename "$skill_dir")" == "$expected_name" ]] && return 0
    node -e '
const fs = require("fs");
const [path, expected] = process.argv.slice(1);
let text;
try {
  text = fs.readFileSync(path, "utf8");
} catch {
  process.exit(1);
}
const frontmatter = text.match(/^---\s*\r?\n([\s\S]*?)\r?\n---/);
const match = frontmatter?.[1].match(/^name:\s*(.*?)\s*$/m);
let name = match?.[1];
if (name && ((name.startsWith(String.fromCharCode(34)) && name.endsWith(String.fromCharCode(34))) || (name.charCodeAt(0) === 39 && name.charCodeAt(name.length - 1) === 39))) {
  name = name.slice(1, -1);
}
process.exit(name === expected ? 0 : 1);
' "$skill_dir/SKILL.md" "$expected_name"
}

get_skill_name_from_dir() {
    local skill_dir="$1"

    [[ -f "$skill_dir/SKILL.md" ]] || return
    node -e '
const fs = require("fs");
const path = require("path");
const skillDir = process.argv[1];
let text;
try {
  text = fs.readFileSync(path.join(skillDir, "SKILL.md"), "utf8");
} catch {
  process.exit(0);
}
const frontmatter = text.match(/^---\s*\r?\n([\s\S]*?)\r?\n---/);
const match = frontmatter?.[1].match(/^name:\s*(.*?)\s*$/m);
let name = match?.[1];
if (name && ((name.startsWith(String.fromCharCode(34)) && name.endsWith(String.fromCharCode(34))) || (name.charCodeAt(0) === 39 && name.charCodeAt(name.length - 1) === 39))) {
  name = name.slice(1, -1);
}
console.log(name || path.basename(skillDir));
' "$skill_dir"
}

get_active_skill_names_from_scope() {
    local scope="$1"
    local root skill_dir

    while IFS= read -r root; do
        [[ -d "$root" ]] || continue
        for skill_dir in "$root"/*; do
            [[ -d "$skill_dir" ]] || continue
            get_skill_name_from_dir "$skill_dir"
        done
    done < <(get_active_skill_roots "$scope") | sort -u
}

get_disabled_skill_names_from_scope() {
    local scope="$1"
    local store record source stored_skill

    store="$(get_disabled_store "$scope")"
    [[ -d "$store" ]] || return

    for record in "$store"/*; do
        [[ -d "$record" && -f "$record/origin-path" ]] || continue
        source="$(<"$record/origin-path")"
        stored_skill="$record/skill"
        [[ -n "$source" ]] && is_active_skill_path_for_scope "$scope" "$source" || continue
        get_skill_name_from_dir "$stored_skill"
    done | sort -u
}

list_skills() {
    local scope="$1"
    local show_enabled="$2"
    local show_disabled="$3"
    local skill_name
    local -a skill_names=()

    echo "Skill scope: $scope"

    if [[ "$show_enabled" == "1" ]]; then
        echo "Enabled skills:"
        while IFS= read -r skill_name; do
            [[ -n "$skill_name" ]] && skill_names+=("$skill_name")
        done < <(get_active_skill_names_from_scope "$scope")
        if (( ${#skill_names[@]} == 0 )); then
            echo "  (none)"
        else
            printf '  %s\n' "${skill_names[@]}"
        fi
    fi

    if [[ "$show_disabled" == "1" ]]; then
        skill_names=()
        echo "Disabled skills:"
        while IFS= read -r skill_name; do
            [[ -n "$skill_name" ]] && skill_names+=("$skill_name")
        done < <(get_disabled_skill_names_from_scope "$scope")
        if (( ${#skill_names[@]} == 0 )); then
            echo "  (none)"
        else
            printf '  %s\n' "${skill_names[@]}"
        fi
    fi
}

disable_skill() {
    local scope="$1"
    local skill_name="$2"
    local store source record destination
    local -a sources=()

    store="$(get_disabled_store "$scope")"
    while IFS= read -r source; do
        [[ -n "$source" ]] && sources+=("$source")
    done < <(get_skill_paths_by_name "$scope" "$skill_name")

    if (( ${#sources[@]} == 0 )); then
        echo "No active copies of '$skill_name' found in $scope scope." >&2
        OPERATION_FAILED=1
        return
    fi

    # Check every destination before moving anything, so a collision cannot
    # leave copies for different agents in different states.
    for source in "${sources[@]}"; do
        if [[ ! -e "$source" && ! -L "$source" ]]; then
            echo "Skill path no longer exists: $source" >&2
            OPERATION_FAILED=1
            return
        fi
        record="$store/$(hash_path "$source")"
        if [[ -e "$record" || -L "$record" ]]; then
            echo "Disabled storage already contains '$skill_name' from $source." >&2
            OPERATION_FAILED=1
            return
        fi
    done

    for source in "${sources[@]}"; do
        record="$store/$(hash_path "$source")"
        destination="$record/skill"
        if ! mkdir -p "$record" || ! printf '%s' "$source" > "$record/origin-path"; then
            echo "Could not prepare disabled storage for '$skill_name'." >&2
            OPERATION_FAILED=1
            return
        fi
        if ! mv "$source" "$destination"; then
            echo "Could not disable '$skill_name' at $source." >&2
            OPERATION_FAILED=1
            return
        fi
        echo "Disabled '$skill_name': $source"
    done
}

enable_skill() {
    local scope="$1"
    local skill_name="$2"
    local store record source stored_skill
    local -a records=()

    store="$(get_disabled_store "$scope")"
    [[ -d "$store" ]] || {
        echo "No disabled copies of '$skill_name' found in $scope scope." >&2
        OPERATION_FAILED=1
        return
    }

    for record in "$store"/*; do
        [[ -d "$record" && -f "$record/origin-path" ]] || continue
        stored_skill="$record/skill"
        if [[ -e "$stored_skill" || -L "$stored_skill" ]] && stored_skill_matches "$stored_skill" "$skill_name"; then
            records+=("$record")
        fi
    done

    if (( ${#records[@]} == 0 )); then
        echo "No disabled copies of '$skill_name' found in $scope scope." >&2
        OPERATION_FAILED=1
        return
    fi

    # Verify every original location is still free before restoring any copy.
    for record in "${records[@]}"; do
        source="$(<"$record/origin-path")"
        if [[ -z "$source" ]] || ! is_active_skill_path_for_scope "$scope" "$source"; then
            echo "Cannot enable '$skill_name': disabled storage has an unexpected original path: ${source:-<missing>}" >&2
            OPERATION_FAILED=1
            return
        fi
        if [[ -e "$source" || -L "$source" ]]; then
            echo "Cannot enable '$skill_name': original path is unavailable: ${source:-<missing>}" >&2
            OPERATION_FAILED=1
            return
        fi
    done

    for record in "${records[@]}"; do
        source="$(<"$record/origin-path")"
        stored_skill="$record/skill"
        if ! mkdir -p "$(dirname "$source")" || ! mv "$stored_skill" "$source"; then
            echo "Could not enable '$skill_name' at $source." >&2
            OPERATION_FAILED=1
            return
        fi
        rm -f "$record/origin-path"
        rmdir "$record" 2>/dev/null || true
        echo "Enabled '$skill_name': $source"
    done
}

change_skill_state() {
    local mode="$1"
    local scope="$2"
    local entry="$3"
    local -a skill_names=()
    local skill_name

    parse_entry "$entry"
    if [[ -n "$SKILL" ]]; then
        skill_names=("${SKILL_NAMES[@]}")
    elif [[ "$mode" == "disable" ]]; then
        while IFS= read -r skill_name; do
            [[ -n "$skill_name" ]] && skill_names+=("$skill_name")
        done < <(get_source_skill_names "$SOURCE" "$scope")
        # A bare entry is normally a skill name; if it is also a known source,
        # the source's installed skills take precedence, matching --uninstall.
        (( ${#skill_names[@]} > 0 )) || skill_names=("$SOURCE")
    else
        skill_names=("$SOURCE")
    fi

    for skill_name in "${skill_names[@]}"; do
        if [[ "$mode" == "disable" ]]; then
            disable_skill "$scope" "$skill_name"
        else
            enable_skill "$scope" "$skill_name"
        fi
    done
}

install_list_entries() {
    local scope="$1"
    local index entry

    for index in "${!SKILL_ENTRIES[@]}"; do
        entry="${SKILL_ENTRIES[$index]}"
        install_entry "$entry" "$scope"
        if [[ "${SKILL_ENTRY_DISABLED[$index]:-0}" == "1" ]]; then
            change_skill_state "disable" "$scope" "$entry"
        fi
    done
}

read_skill_list() {
    local list_file="$1"
    local list_dir line entry disabled

    [[ -f "$list_file" ]] || fail_usage "Skill list file not found: $list_file"
    list_dir="$(cd "$(dirname "$list_file")" && pwd)"

    while IFS= read -r line || [[ -n "$line" ]]; do
        entry="${line%$'\r'}"
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        [[ -z "$entry" || "$entry" == \#* ]] && continue

        disabled=0
        if [[ "$entry" == --* ]]; then
            disabled=1
            entry="${entry#--}"
            entry="${entry#"${entry%%[![:space:]]*}"}"
            entry="${entry%"${entry##*[![:space:]]}"}"
            [[ -n "$entry" ]] || fail_usage "Disabled skill entry is empty in: $list_file"
        fi

        parse_entry "$entry"
        # Explicit relative paths are resolved from the list file's directory.
        if [[ "$SOURCE" == . || "$SOURCE" == .. || "$SOURCE" == ./* || "$SOURCE" == ../* ]]; then
            entry="$list_dir/$SOURCE"
            [[ -n "$SKILL" ]] && entry+=":$SKILL"
        fi
        SKILL_ENTRIES+=("$entry")
        SKILL_ENTRY_DISABLED+=("$disabled")
    done < "$list_file"
}

main() {
    local scope="${1:-}"
    local mode="install"
    local list_file=""
    local argument
    local list_enabled=0
    local list_disabled=0
    PROJECT_DIR="$(pwd -P)"
    OPERATION_FAILED=0
    SKILL_ENTRIES=()
    SKILL_ENTRY_DISABLED=()
    AGENT_ARGS=()
    if (( ${#TARGET_AGENTS[@]} > 0 )); then
        AGENT_ARGS=("-a" "${TARGET_AGENTS[@]}")
    fi

    case "$scope" in
        global|local)
            shift
            ;;
        list)
            scope="local"
            mode="list"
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
            list)
                [[ "$mode" == "install" ]] || fail_usage "Only one mode or command may be specified"
                mode="list"
                ;;
            --uninstall|--reinstall|--clean|--disable|--enable)
                [[ "$mode" == "install" ]] || fail_usage "Only one mode may be specified"
                mode="${argument#--}"
                ;;
            --enabled)
                [[ "$mode" == "list" ]] || fail_usage "--enabled may only be used with list"
                list_enabled=1
                ;;
            --disabled)
                [[ "$mode" == "list" ]] || fail_usage "--disabled may only be used with list"
                list_disabled=1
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
        [[ "$mode" != "list" ]] || fail_usage "--file may not be used with list"
        (( ${#SKILL_ENTRIES[@]} == 0 )) || fail_usage "Use either --file or manual skill entries, not both"
        read_skill_list "$list_file"
    fi

    if [[ "$mode" == "list" ]]; then
        (( ${#SKILL_ENTRIES[@]} == 0 )) || fail_usage "list does not accept skill entries"
        if (( list_enabled == 0 && list_disabled == 0 )); then
            list_enabled=1
            list_disabled=1
        fi
        list_skills "$scope" "$list_enabled" "$list_disabled"
        return
    fi

    (( ${#SKILL_ENTRIES[@]} > 0 )) || fail_usage "No skill entries were provided"
    echo "Skill scope: $scope"
    case "$mode" in
        install)
            install_list_entries "$scope"
            ;;
        uninstall)
            for entry in "${SKILL_ENTRIES[@]}"; do
                uninstall_entry "$entry" "$scope"
            done
            ;;
        reinstall)
            for entry in "${SKILL_ENTRIES[@]}"; do
                uninstall_entry "$entry" "$scope"
            done
            install_list_entries "$scope"
            ;;
        clean)
            clean_scope "$scope"
            install_list_entries "$scope"
            ;;
        disable|enable)
            for entry in "${SKILL_ENTRIES[@]}"; do
                change_skill_state "$mode" "$scope" "$entry"
            done
            ;;
    esac
    (( OPERATION_FAILED == 0 )) || exit 1
    echo "All tasks completed."
}

main "$@"
