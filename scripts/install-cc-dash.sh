#!/usr/bin/env bash
# cc-dash / cc-state を ~/.local/bin に置き、Claude Code の hooks を settings.json に追記する。
# 何度流しても同じ結果になる。単体でも install.sh からでも実行できる。
set -eu

readonly REPO="$(cd "$(dirname "$0")/.." && pwd)"
readonly BIN_DIR="$HOME/.local/bin"
readonly SETTINGS="$HOME/.claude/settings.json"
readonly COMMANDS="cc-dash cc-state"
# hook のイベント名と cc-state に渡す引数
readonly HOOKS="SessionStart:start UserPromptSubmit:prompt PostToolUse:resume Notification:waiting Stop:done SessionEnd:clear"

# 既に同じ command があれば足さない
readonly MERGE_FILTER='
.hooks[$event] = ((.hooks[$event] // []) as $entries
  | if any($entries[]?; any(.hooks[]?; .command == $command)) then $entries
    else $entries + [{hooks: [{type: "command", command: $command}]}] end)'

link_commands() {
  local name
  mkdir -p "$BIN_DIR"
  for name in $COMMANDS; do
    chmod +x "$REPO/bin/$name"
    ln -snf "$REPO/bin/$name" "$BIN_DIR/$name"
    echo "linked $BIN_DIR/$name"
  done
}

hook_command() { # <cc-state の引数>
  printf 's="$HOME/.local/bin/cc-state"; [ -x "$s" ] && "$s" %s; exit 0' "$1"
}

merged_settings() { # <現在の設定 JSON>
  local json="$1" pair
  for pair in $HOOKS; do
    # コマンド置換の中では set -e が効かないので、jq の失敗をここで拾う
    json=$(printf '%s' "$json" | jq --arg event "${pair%%:*}" \
      --arg command "$(hook_command "${pair##*:}")" "$MERGE_FILTER") || return 1
  done
  printf '%s\n' "$json"
}

install_hooks() {
  if ! command -v jq >/dev/null 2>&1; then
    echo "jq が無いので hooks の追記を飛ばします（jq を入れてから再実行してください）" >&2
    return 0
  fi
  local current merged backup
  mkdir -p "$(dirname "$SETTINGS")"
  [ -s "$SETTINGS" ] || echo '{}' > "$SETTINGS"
  if ! current=$(jq -e 'if type == "object" then . else error("not an object") end' "$SETTINGS" 2>/dev/null); then
    echo "$SETTINGS を JSON オブジェクトとして読めないので、hooks の追記を中止します" >&2
    return 1
  fi
  # 既存の hooks が想定外の形だとマージに失敗する。そのときはファイルに触らない
  if ! merged=$(merged_settings "$current" 2>/dev/null) \
    || ! printf '%s' "$merged" | jq -e 'type == "object" and (.hooks | type == "object")' >/dev/null 2>&1; then
    echo "hooks をマージできませんでした。$SETTINGS は変更していません（hooks の形を確認してください）" >&2
    return 1
  fi
  if [ "$merged" = "$current" ]; then
    echo "hooks は設定済みです"
    return 0
  fi
  backup="$SETTINGS.bak-cc-dash.$(date +%Y%m%d%H%M%S)"
  cp "$SETTINGS" "$backup"
  # mv で置き換えず中身だけ書く。シンボリックリンクと権限を保つため
  printf '%s\n' "$merged" > "$SETTINGS"
  echo "hooks を ${SETTINGS} に追記しました（元のファイル: ${backup}）"
}

link_commands
install_hooks
