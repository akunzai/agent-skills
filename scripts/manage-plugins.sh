#!/usr/bin/env bash
set -euo pipefail

action="${1:-}"
if [[ -z "$action" ]]; then
  echo "Usage: manage-plugins.sh <install|upgrade|uninstall> [options]" >&2
  exit 64
fi
shift

case "$action" in
  install | upgrade | uninstall) ;;
  *)
    echo "ERROR: unsupported action '$action'." >&2
    exit 64
    ;;
esac

case "$action" in
  install) action_label="Install" ;;
  upgrade) action_label="Upgrade" ;;
  uninstall) action_label="Uninstall" ;;
esac

usage() {
  cat <<EOF
Usage: ${action}.sh [options]

Interactively $action this repository's plugins in supported agent runtimes.
Plugin state is detected before any change.

Options:
  --runtime <name>  Limit $action to antigravity (agy), claude, codex, or copilot
  --plugin <name>   Limit $action to one marketplace plugin, or all
  --scope <scope>   Claude Code scope: user (default), project, or local
  --local           Register this checkout instead of akunzai/agent-skills
  --threshold <0-1> CodexBar quota threshold for install/upgrade (default: 0.9)
  --keep-state      Preserve CodexBar quota state during uninstall
  --interactive     Show selection prompts even when stdin is not a TTY
  --yes             Apply selected changes without confirmation
  -h, --help        Show this help
EOF
}

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
marketplace_json="$repo_root/.claude-plugin/marketplace.json"
marketplace_name="akunzai-agent-skills"
marketplace_source="akunzai/agent-skills"
runtime=""
plugin_filter=""
scope="user"
interactive=false
assume_yes=false
codexbar_threshold="0.9"
threshold_set=false
keep_state=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --runtime)
      runtime="${2:?--runtime requires antigravity, claude, codex, or copilot}"
      shift 2
      ;;
    --runtime=*)
      runtime="${1#--runtime=}"
      shift
      ;;
    --plugin)
      plugin_filter="${2:?--plugin requires a plugin name or all}"
      shift 2
      ;;
    --plugin=*)
      plugin_filter="${1#--plugin=}"
      shift
      ;;
    --scope)
      scope="${2:?--scope requires user, project, or local}"
      shift 2
      ;;
    --scope=*)
      scope="${1#--scope=}"
      shift
      ;;
    --local)
      marketplace_source="$repo_root"
      shift
      ;;
    --threshold)
      codexbar_threshold="${2:?--threshold requires a value}"
      threshold_set=true
      shift 2
      ;;
    --threshold=*)
      codexbar_threshold="${1#--threshold=}"
      threshold_set=true
      shift
      ;;
    --keep-state)
      keep_state=true
      shift
      ;;
    --interactive)
      interactive=true
      shift
      ;;
    --yes)
      assume_yes=true
      shift
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 64
      ;;
  esac
done

if ! command -v jq >/dev/null 2>&1; then
  echo "ERROR: jq is required; install it before running ${action}.sh." >&2
  exit 69
fi
# Windows jq.exe (scoop, winget) ends every output line with CRLF, which would
# leak "\r" into plugin names and ids. Strip it; pipefail keeps jq -e's status.
jq() { command jq "$@" | tr -d '\r'; }
if [[ ! -f "$marketplace_json" ]]; then
  echo "ERROR: marketplace manifest not found: $marketplace_json" >&2
  exit 66
fi
case "$runtime" in
  agy) runtime="antigravity" ;;
esac
if [[ -n "$runtime" && "$runtime" != "antigravity" && "$runtime" != "claude" && "$runtime" != "codex" && "$runtime" != "copilot" ]]; then
  echo "ERROR: unsupported runtime '$runtime' (expected antigravity, claude, codex, or copilot)." >&2
  exit 64
fi
if [[ "$scope" != "user" && "$scope" != "project" && "$scope" != "local" ]]; then
  echo "ERROR: unsupported Claude Code scope '$scope'." >&2
  exit 64
fi
if [[ "$threshold_set" == true && "$action" == "uninstall" ]]; then
  echo "ERROR: --threshold is only valid for install and upgrade." >&2
  exit 64
fi
if [[ "$keep_state" == true && "$action" != "uninstall" ]]; then
  echo "ERROR: --keep-state is only valid for uninstall." >&2
  exit 64
fi
if ! [[ "$codexbar_threshold" =~ ^[0-9]*\.?[0-9]+$ ]] \
  || ! awk -v t="$codexbar_threshold" 'BEGIN { exit !(t > 0 && t <= 1) }'; then
  echo "ERROR: --threshold must be a number greater than 0 and at most 1, got: $codexbar_threshold" >&2
  exit 64
fi

is_windows() {
  if [[ "${AGENT_SKILLS_OS:-}" == "windows" ]]; then
    return 0
  fi
  if [[ "${AGENT_SKILLS_OS:-}" == "linux" || "${AGENT_SKILLS_OS:-}" == "darwin" ]]; then
    return 1
  fi
  case "$(uname -s 2>/dev/null || true)" in
    CYGWIN* | MINGW* | MSYS*) return 0 ;;
    *) [[ "${OS:-}" == "Windows_NT" ]] ;;
  esac
}

# The fix has to go through the Windows UI: UserChoice carries a hash that only
# the system writes, so an association changed with ftype or a registry edit is
# rejected and the "open with" dialog keeps coming back.
print_sh_association_fix() {
  cat >&2 <<'EOF'
  To fix it, use the Windows UI (ftype and registry edits fail the hash check):
    1. Right-click any .sh file > Open with > Choose another app.
    2. Browse to bin\bash.exe in the Git for Windows folder, usually
       C:\Program Files\Git\bin\bash.exe (not git-bash.exe one level up).
    3. Choose to always use this app for .sh files.
  About file associations:
  https://learn.microsoft.com/windows/win32/shell/fa-file-types
EOF
}

check_windows_environment() {
  is_windows || return 0

  local git_bash=""
  local candidate
  for candidate in \
    "C:/Program Files/Git/bin/bash.exe" \
    "C:/Program Files (x86)/Git/bin/bash.exe" \
    "${LOCALAPPDATA:-$HOME/AppData/Local}/Programs/Git/bin/bash.exe"; do
    if [[ -f "$candidate" ]]; then
      git_bash="$candidate"
      break
    fi
  done
  if [[ -z "$git_bash" ]] && command -v git >/dev/null 2>&1; then
    local git_exec root
    git_exec="$(git --exec-path 2>/dev/null || true)"
    if [[ -n "$git_exec" ]]; then
      root="$(cd "$git_exec/../../.." 2>/dev/null && pwd)"
      if [[ -f "$root/bin/bash.exe" ]]; then
        git_bash="$root/bin/bash.exe"
      fi
    fi
  fi

  if [[ -z "$git_bash" ]]; then
    cat >&2 <<'EOF'
WARNING: Git Bash (bin/bash.exe) was not found in standard locations.
  Install Git for Windows (https://git-scm.com/download/win) to ensure
  agent plugins and lifecycle scripts run properly on Windows.
EOF
  fi

  if command -v reg.exe >/dev/null 2>&1; then
    local prog_id="" open_cmd=""
    # reg.exe fails when the key is missing; that is a case to warn about, not
    # a reason for set -e to abort setup.
    prog_id="$(MSYS_NO_PATHCONV=1 reg.exe query "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.sh\UserChoice" /v ProgId 2>/dev/null \
      | awk '/ProgId/{print $NF}' | tr -d '\r' || true)"
    if [[ -n "$prog_id" ]]; then
      open_cmd="$(MSYS_NO_PATHCONV=1 reg.exe query "HKCR\\${prog_id}\\shell\\open\\command" 2>/dev/null \
        | tr -d '\r' | grep -i 'REG_' || true)"
    fi

    if [[ -z "$prog_id" || -z "$open_cmd" ]]; then
      cat >&2 <<'EOF'
WARNING: Windows file association for .sh scripts is not configured.
  CLI agents invoking .sh hooks via file activation may trigger infinite
  'How do you want to open this file?' dialogs (UserChoice hash protection).
EOF
      print_sh_association_fix
    elif [[ "$open_cmd" =~ git-bash\.exe ]]; then
      cat >&2 <<'EOF'
WARNING: Windows .sh file association is currently set to git-bash.exe (GUI MinTTY).
  This causes rapid terminal window flashing and lost stdio when hooks fire.
EOF
      print_sh_association_fix
    fi
  fi
}

if [[ "$action" != "uninstall" ]]; then
  check_windows_environment
fi

runtime_label() {
  case "$1" in
    antigravity) echo "Antigravity CLI" ;;
    claude) echo "Claude Code" ;;
    codex) echo "Codex CLI" ;;
    copilot) echo "GitHub Copilot CLI" ;;
  esac
}

runtime_bin() {
  case "$1" in
    antigravity) echo "agy" ;;
    *) echo "$1" ;;
  esac
}

plugin_source_path() {
  jq -r --arg name "$1" '.plugins[] | select(.name == $name) | .source' "$marketplace_json"
}

plugin_display_id() {
  if [[ "$runtime" == "antigravity" ]]; then
    printf '%s\n' "$1"
  else
    printf '%s@%s\n' "$1" "$marketplace_name"
  fi
}

# Runtime command contracts are intentionally kept in these adapters. The plan
# does not parse status output and does not branch on runtime for catalog
# filter or upgrade. Current authoritative references:
# - Antigravity CLI: agy plugin install/uninstall/list (root plugin.json)
# - Claude Code: https://code.claude.com/docs/en/plugin-marketplaces
# - Codex: https://developers.openai.com/codex/developer-commands?surface=cli#cli-codex-plugin-marketplace
# - Copilot CLI: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-marketplace
antigravity_target() {
  local name="${1%@*}"
  local rel
  rel="$(plugin_source_path "$name")"
  rel="${rel#./}"
  if [[ "$marketplace_source" == "$repo_root" ]]; then
    printf '%s/%s\n' "$repo_root" "$rel"
  else
    printf 'https://github.com/%s/tree/main/%s\n' "$marketplace_source" "$rel"
  fi
}
antigravity_list_plugins() { agy plugin list --json 2>/dev/null || echo '[]'; }
antigravity_load_status() { antigravity_installed_output="$(antigravity_list_plugins)"; }
antigravity_is_installed() {
  local name="${1%@*}"
  if [[ "$name" == "cheap-dev-workers" ]]; then
    local agent
    for agent in repo-explorer.md evidence-collector.md log-summarizer.md; do
      [[ -f "$HOME/.gemini/config/agents/$agent" ]] && return 0
    done
    return 1
  fi
  jq -e --arg name "$name" 'any(.[]; .name == $name)' \
    <<<"$antigravity_installed_output" >/dev/null 2>&1
}
antigravity_marketplace_registered() { true; }
antigravity_supports_plugin() {
  local source_path="$2"
  [[ -f "$repo_root/${source_path#./}/plugin.json" || -d "$repo_root/${source_path#./}/antigravity-agents" ]]
}
antigravity_add_marketplace() { :; }
antigravity_refresh_marketplace() { :; }
antigravity_install_plugin() {
  local name="${1%@*}"
  if [[ "$name" == "cheap-dev-workers" ]]; then
    echo "  syncing cheap-dev-workers Antigravity personal agents..."
    bash "$repo_root/plugins/cheap-dev-workers/scripts/install-antigravity-agents.sh"
    return
  fi
  agy plugin install "$(antigravity_target "$1")"
}
antigravity_upgrade_notice() { :; }
antigravity_upgrade_summary() { :; }
antigravity_upgrade_plugin() {
  local name="${1%@*}"
  if [[ "$name" == "cheap-dev-workers" ]]; then
    echo "  syncing cheap-dev-workers Antigravity personal agents..."
    bash "$repo_root/plugins/cheap-dev-workers/scripts/install-antigravity-agents.sh"
    return
  fi
  echo "  upgrading $name"
  agy plugin install "$(antigravity_target "$1")"
}
antigravity_uninstall_plugin() {
  local name="${1%@*}"
  if [[ "$name" == "cheap-dev-workers" ]]; then
    echo "  removing cheap-dev-workers Antigravity personal agents..."
    bash "$repo_root/plugins/cheap-dev-workers/scripts/uninstall-antigravity-agents.sh"
    return
  fi
  agy plugin uninstall "$name"
}
claude_list_plugins() { claude plugin list --json 2>/dev/null || echo '[]'; }
claude_list_marketplaces() { claude plugin marketplace list --json 2>/dev/null || echo '[]'; }
claude_load_status() {
  claude_installed_output="$(claude_list_plugins)"
  claude_marketplace_output="$(claude_list_marketplaces)"
}
claude_is_installed() {
  jq -e --arg id "$1" --arg scope "$scope" \
    'any(.[]; .id == $id and .scope == $scope)' \
    <<<"$claude_installed_output" >/dev/null 2>&1
}
claude_marketplace_registered() {
  jq -e --arg name "$marketplace_name" 'any(.[]; .name == $name)' \
    <<<"$claude_marketplace_output" >/dev/null 2>&1
}
# Claude Code keeps a marketplace declared in settings.json
# (extraKnownMarketplaces) apart from the one it has registered. When the two
# name different sources under one name, every /plugin run tries to add the
# declared one and fails: 'clone directory name "<name>" is the registered
# marketplace "<name>"'s directory'. Refuse to create or extend that split.
# Printed as github:<repo> or directory:<path>; empty when absent or unknown.
claude_source_key() {
  jq -r 'if .source == "github" then "github:\(.repo)"
    elif .source == "directory" then "directory:\(.path // .installLocation)"
    else empty end' 2>/dev/null
}
claude_check_marketplace_source() {
  local settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
  local wanted declared registered
  if [[ "$marketplace_source" == "$repo_root" ]]; then
    wanted="directory:$repo_root"
  else
    wanted="github:$marketplace_source"
  fi
  declared=""
  if [[ -f "$settings" ]]; then
    declared="$(jq -c --arg name "$marketplace_name" \
      '.extraKnownMarketplaces[$name].source // empty' "$settings" 2>/dev/null \
      | claude_source_key)"
  fi
  registered="$(jq -c --arg name "$marketplace_name" \
    '.[] | select(.name == $name)' <<<"$claude_marketplace_output" \
    | claude_source_key)"

  if [[ -n "$declared" && -n "$registered" && "$declared" != "$registered" ]]; then
    cat >&2 <<EOF
ERROR: Claude Code marketplace "$marketplace_name" is registered as
  $registered
but $settings declares it as
  $declared
Every /plugin run will fail until they match. Either remove the registration
and let settings.json re-add it (this uninstalls its plugins; reinstall them
afterwards):
  claude plugin marketplace remove $marketplace_name
or change extraKnownMarketplaces.$marketplace_name in $settings to the
registered source.
EOF
    return 1
  fi
  if [[ -n "$declared" && "$declared" != "$wanted" ]] \
    && ! claude_marketplace_registered; then
    cat >&2 <<EOF
ERROR: this run would register Claude Code marketplace "$marketplace_name" as
  $wanted
but $settings declares it as
  $declared
Rerun with the declared source$([[ "$wanted" == directory:* ]] && echo " (drop --local)"), or change
extraKnownMarketplaces.$marketplace_name in $settings first.
EOF
    return 1
  fi
}
claude_supports_plugin() { true; }
claude_add_marketplace() { claude plugin marketplace add "$marketplace_source"; }
claude_refresh_marketplace() {
  echo "  refreshing marketplace: $marketplace_name"
  claude plugin marketplace update "$marketplace_name"
}
claude_install_plugin() { claude plugin install "$1" --scope "$scope" --yes; }
claude_upgrade_notice() { :; }
claude_upgrade_summary() { :; }
claude_upgrade_plugin() {
  echo "  upgrading $1"
  claude plugin update "$1" --scope "$scope" --yes
}
claude_uninstall_plugin() { claude plugin uninstall "$1" --scope "$scope" --yes; }

codex_list_plugins() { codex plugin list --json 2>/dev/null || echo '{"installed":[]}'; }
codex_list_marketplaces() { codex plugin marketplace list --json 2>/dev/null || echo '{"marketplaces":[]}'; }
codex_load_status() {
  codex_installed_output="$(codex_list_plugins)"
  codex_marketplace_output="$(codex_list_marketplaces)"
}
codex_is_installed() {
  jq -e --arg id "$1" \
    'any(.installed[]?; .pluginId == $id and .installed == true)' \
    <<<"$codex_installed_output" >/dev/null 2>&1
}
codex_marketplace_registered() {
  jq -e --arg name "$marketplace_name" \
    'any(.marketplaces[]?; .name == $name)' \
    <<<"$codex_marketplace_output" >/dev/null 2>&1
}
# Codex resolves plugins from .agents/plugins/marketplace.json, not from the
# Claude marketplace; an entry missing there is "not found" even with a manifest.
# https://developers.openai.com/codex/plugins/build
codex_supports_plugin() {
  jq -e --arg name "$1" 'any(.plugins[]?; .name == $name)' \
    "$repo_root/.agents/plugins/marketplace.json" >/dev/null 2>&1
}
codex_add_marketplace() { codex plugin marketplace add "$marketplace_source"; }
codex_refresh_marketplace() {
  echo "  refreshing marketplace: $marketplace_name"
  codex plugin marketplace upgrade "$marketplace_name"
}
codex_install_plugin() { codex plugin add "$1"; }
codex_upgrade_notice() {
  echo "  Note: Codex upgrades the full $marketplace_name marketplace snapshot."
}
codex_upgrade_summary() {
  echo "  Codex refreshed the full marketplace snapshot."
}
codex_upgrade_plugin() { :; }
codex_uninstall_plugin() { codex plugin remove "$1"; }

copilot_list_plugins() { copilot plugin list 2>/dev/null || true; }
copilot_list_marketplaces() { copilot plugin marketplace list 2>/dev/null || true; }
copilot_load_status() {
  copilot_installed_output="$(copilot_list_plugins)"
  copilot_marketplace_output="$(copilot_list_marketplaces)"
}
copilot_is_installed() { [[ "$copilot_installed_output" == *"$1"* ]]; }
copilot_marketplace_registered() { [[ "$copilot_marketplace_output" == *"$marketplace_name"* ]]; }
copilot_supports_plugin() { true; }
copilot_add_marketplace() { copilot plugin marketplace add "$marketplace_source"; }
copilot_refresh_marketplace() {
  echo "  refreshing marketplace: $marketplace_name"
  copilot plugin marketplace update "$marketplace_name"
}
copilot_install_plugin() { copilot plugin install "$1"; }
copilot_upgrade_notice() { :; }
copilot_upgrade_summary() { :; }
copilot_upgrade_plugin() {
  echo "  upgrading $1"
  copilot plugin update "$1"
}
copilot_uninstall_plugin() { copilot plugin uninstall "$1"; }

runtime_call() {
  local operation="$1"
  shift
  "${runtime}_${operation}" "$@"
}

plugins=()
while IFS= read -r name; do
  plugins+=("$name")
done < <(jq -r '.plugins[].name' "$marketplace_json")

if [[ ${#plugins[@]} -eq 0 ]]; then
  echo "ERROR: no plugins found in $marketplace_json" >&2
  exit 65
fi

if [[ -z "$runtime" ]]; then
  if [[ "$interactive" != true && ( ! -t 0 || ! -t 1 ) ]]; then
    echo "ERROR: choose a runtime with --runtime when ${action} is not interactive." >&2
    exit 64
  fi

  available_runtimes=()
  for candidate in antigravity claude codex copilot; do
    if command -v "$(runtime_bin "$candidate")" >/dev/null 2>&1; then
      available_runtimes+=("$candidate")
    fi
  done
  if [[ ${#available_runtimes[@]} -eq 0 ]]; then
    echo "ERROR: none of agy, claude, codex, or copilot were found on PATH." >&2
    exit 69
  fi

  echo ""
  echo "Detected agent runtimes:"
  index=1
  for candidate in "${available_runtimes[@]}"; do
    printf '  %s) %s\n' "$index" "$(runtime_label "$candidate")"
    index=$((index + 1))
  done
  printf 'Select a runtime to %s: ' "$action"
  read -r reply
  if ! [[ "$reply" =~ ^[0-9]+$ ]] \
    || (( reply < 1 || reply > ${#available_runtimes[@]} )); then
    echo "ERROR: invalid runtime selection '$reply'." >&2
    exit 64
  fi
  runtime="${available_runtimes[reply - 1]}"
fi

runtime_cli="$(runtime_bin "$runtime")"
if ! command -v "$runtime_cli" >/dev/null 2>&1; then
  echo "ERROR: $runtime_cli CLI not found on PATH." >&2
  exit 69
fi

compatible_plugins=()
for name in "${plugins[@]}"; do
  if is_windows && [[ "$action" != "uninstall" && "$name" == "codexbar-quota-handoff" ]]; then
    continue
  fi
  source_path="$(plugin_source_path "$name")"
  if runtime_call supports_plugin "$name" "$source_path"; then
    compatible_plugins+=("$name")
  fi
done
plugins=(${compatible_plugins[@]+"${compatible_plugins[@]}"})

runtime_call load_status
if [[ "$runtime" == "claude" && "$action" != "uninstall" ]]; then
  claude_check_marketplace_source || exit 1
fi

is_installed() {
  runtime_call is_installed "$1@$marketplace_name"
}

selected_plugins=()
if [[ -n "$plugin_filter" && "$plugin_filter" != "all" ]]; then
  if is_windows && [[ "$action" != "uninstall" && "$plugin_filter" == "codexbar-quota-handoff" ]]; then
    echo "ERROR: codexbar-quota-handoff requires macOS (CodexBar is not available on Windows)." >&2
    exit 64
  fi
  found=false
  for name in ${plugins[@]+"${plugins[@]}"}; do
    if [[ "$name" == "$plugin_filter" ]]; then
      found=true
      selected_plugins+=("$name")
      break
    fi
  done
  if [[ "$found" == false ]]; then
    echo "ERROR: unknown or incompatible plugin '$plugin_filter' for $runtime." >&2
    exit 64
  fi
elif [[ "$interactive" == true || ( -t 0 && -t 1 ) ]]; then
  echo ""
  echo "Plugins available for $(runtime_label "$runtime"):"
  index=1
  for name in ${plugins[@]+"${plugins[@]}"}; do
    state="not installed"
    if is_installed "$name"; then
      state="installed"
    fi
    printf '  %s) %s [%s]\n' "$index" "$name" "$state"
    index=$((index + 1))
  done
  printf 'Select plugins (numbers separated by commas, or all): '
  read -r reply
  if [[ "$reply" == "all" || -z "$reply" ]]; then
    selected_plugins=(${plugins[@]+"${plugins[@]}"})
  else
    IFS=',' read -r -a selections <<<"$reply"
    for selection in "${selections[@]}"; do
      selection="${selection//[[:space:]]/}"
      if ! [[ "$selection" =~ ^[0-9]+$ ]] \
        || (( selection < 1 || selection > ${#plugins[@]} )); then
        echo "ERROR: invalid plugin selection '$selection'." >&2
        exit 64
      fi
      selected_plugins+=("${plugins[selection - 1]}")
    done
  fi
else
  selected_plugins=(${plugins[@]+"${plugins[@]}"})
fi

target_plugins=()
for name in ${selected_plugins[@]+"${selected_plugins[@]}"}; do
  installed=false
  if is_installed "$name"; then
    installed=true
  fi
  case "$action" in
    install)
      if [[ "$installed" == true ]]; then
        echo "  already installed: $(plugin_display_id "$name")"
        if [[ "$name" == "codexbar-quota-handoff" ]]; then
          # CodexBar may have dropped its hook rules; reconcile them.
          echo "  checking codexbar-quota-handoff host integration..."
          bash "$repo_root/plugins/codexbar-quota-handoff/scripts/configure-host.sh" \
            --threshold "$codexbar_threshold" --runtime "$runtime"
        elif [[ "$runtime" == "codex" && "$name" == "cheap-dev-workers" ]]; then
          # Personal agents may be stale even when the plugin is installed.
          echo "  syncing cheap-dev-workers Codex personal agents..."
          bash "$repo_root/plugins/cheap-dev-workers/scripts/install-codex-agents.sh"
        elif [[ "$runtime" == "antigravity" && "$name" == "cheap-dev-workers" ]]; then
          # Personal agents may be stale even when already present.
          echo "  syncing cheap-dev-workers Antigravity personal agents..."
          bash "$repo_root/plugins/cheap-dev-workers/scripts/install-antigravity-agents.sh"
        fi
      else
        target_plugins+=("$name")
      fi
      ;;
    upgrade | uninstall)
      if [[ "$installed" == true ]]; then
        target_plugins+=("$name")
      else
        echo "  not installed: $(plugin_display_id "$name")"
      fi
      ;;
  esac
done

if [[ ${#target_plugins[@]} -eq 0 ]]; then
  echo "Nothing to $action for $runtime."
  exit 0
fi

if [[ "$action" == "upgrade" ]]; then
  runtime_call upgrade_notice
fi

if [[ "$assume_yes" == false ]]; then
  printf '%s %s plugin(s) for %s? [y/N] ' \
    "$action_label" "${#target_plugins[@]}" "$(runtime_label "$runtime")"
  read -r reply
  if [[ ! "$reply" =~ ^[Yy]$ ]]; then
    echo "$action_label cancelled."
    exit 0
  fi
fi

case "$action" in
  install)
    if ! runtime_call marketplace_registered; then
      echo "  adding marketplace: $marketplace_source"
      runtime_call add_marketplace
    fi
    for name in "${target_plugins[@]}"; do
      echo "  installing $(plugin_display_id "$name")"
      runtime_call install_plugin "$name@$marketplace_name"
    done
    ;;
  upgrade)
    if ! runtime_call marketplace_registered; then
      echo "  adding marketplace: $marketplace_source"
      runtime_call add_marketplace
    fi
    runtime_call refresh_marketplace
    runtime_call upgrade_summary
    for name in "${target_plugins[@]}"; do
      runtime_call upgrade_plugin "$name@$marketplace_name"
    done
    ;;
  uninstall)
    for name in "${target_plugins[@]}"; do
      echo "  uninstalling $(plugin_display_id "$name")"
      runtime_call uninstall_plugin "$name@$marketplace_name"
    done
    ;;
esac

if [[ "$runtime" == "codex" ]]; then
  for name in "${target_plugins[@]}"; do
    if [[ "$name" == "cheap-dev-workers" ]]; then
      case "$action" in
        install | upgrade)
          echo "  syncing cheap-dev-workers Codex personal agents..."
          bash "$repo_root/plugins/cheap-dev-workers/scripts/install-codex-agents.sh"
          ;;
        uninstall)
          echo "  removing cheap-dev-workers Codex personal agents..."
          bash "$repo_root/plugins/cheap-dev-workers/scripts/uninstall-codex-agents.sh"
          ;;
      esac
      break
    fi
  done
fi

for name in "${target_plugins[@]}"; do
  if [[ "$name" == "codexbar-quota-handoff" ]]; then
    case "$action" in
      install | upgrade)
        echo "  configuring codexbar-quota-handoff host integration..."
        bash "$repo_root/plugins/codexbar-quota-handoff/scripts/configure-host.sh" \
          --threshold "$codexbar_threshold" --runtime "$runtime"
        ;;
      uninstall)
        echo "  removing codexbar-quota-handoff host integration..."
        cleanup_args=(--runtime "$runtime")
        if [[ "$keep_state" == true ]]; then
          cleanup_args+=(--keep-state)
        fi
        bash "$repo_root/plugins/codexbar-quota-handoff/scripts/remove-host.sh" \
          ${cleanup_args[@]+"${cleanup_args[@]}"}
        ;;
    esac
    break
  fi
done

echo "Done. Start a new $runtime session to pick up plugin changes."
