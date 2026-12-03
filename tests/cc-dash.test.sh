#!/usr/bin/env bash
# cc-state / cc-dash / install-cc-dash.sh のテスト。
# 実行: bash tests/cc-dash.test.sh
# tmux / gh / git は偽物に差し替えるので、実際のセッションや GitHub には触れない。
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC_STATE="$ROOT/bin/cc-state"
CC_DASH="$ROOT/bin/cc-dash"
INSTALLER="$ROOT/scripts/install-cc-dash.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-dash-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAKE_BIN="$WORK/fakebin"
mkdir -p "$FAKE_BIN"
export TMUX_LOG="$WORK/tmux.log"
export TMUX_FIXTURE="$WORK/panes.txt"
export CC_DASH_NOTIFY=0
export NO_COLOR=1

cat > "$FAKE_BIN/tmux" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$TMUX_LOG"
case "$1" in
  list-panes)
    [ -n "${TMUX_FAIL:-}" ] && exit 1
    cat "$TMUX_FIXTURE"
    ;;
  display-message) printf '%s\n' "${TMUX_DISPLAY:-}" ;;
esac
EOF
chmod +x "$FAKE_BIN/tmux"
export PATH="$FAKE_BIN:$PATH"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok   - %s\n' "$1"; }
ng() { fail=$((fail + 1)); printf 'FAIL - %s\n       %s\n' "$1" "$2"; }

assert_contains() { # name haystack needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) ng "$1" "expected to contain: [$3] / got: [$2]" ;;
  esac
}

assert_not_contains() {
  case "$2" in
    *"$3"*) ng "$1" "expected NOT to contain: [$3] / got: [$2]" ;;
    *) ok "$1" ;;
  esac
}

assert_eq() { # name actual expected
  if [ "$2" = "$3" ]; then ok "$1"; else ng "$1" "expected: [$3] / got: [$2]"; fi
}

reset_log() { : > "$TMUX_LOG"; }
log() { cat "$TMUX_LOG"; }

# ---------------------------------------------------------------- cc-state

reset_log
out=$(env -u TMUX_PANE "$CC_STATE" done </dev/null 2>&1)
assert_eq "state: tmux の外では何もしない" "$(log)" ""
assert_eq "state: tmux の外でも出力なし" "$out" ""

export TMUX_PANE="%7"

reset_log
out=$(printf '%s' '{"prompt":"  認証ミドルウェアの\n テスト追加;","cwd":"/work/api"}' | "$CC_STATE" prompt 2>&1)
assert_eq "state prompt: 標準出力は空（プロンプトに混ざらない）" "$out" ""
assert_contains "state prompt: 対象ペインに書く" "$(log)" "set-option -p -t %7"
assert_contains "state prompt: 作業中にする" "$(log)" "@cc_state working"
assert_contains "state prompt: 空白をまとめ末尾の ; を落とす" "$(log)" "@cc_task 認証ミドルウェアの テスト追加 "
assert_contains "state prompt: cwd を保存" "$(log)" "@cc_cwd /work/api"

reset_log
printf '%s' '{"prompt":"a | b"}' | "$CC_STATE" prompt
assert_contains "state prompt: 区切り文字の縦棒は置き換える" "$(log)" "@cc_task a / b "

reset_log
printf '%s' '{"prompt":"fix \u001b[31mRED\u001b[0m \u0007bell \u009b2J"}' | "$CC_STATE" prompt
assert_not_contains "state prompt: ESC を残さない" "$(log)" "$(printf '\033')"
assert_not_contains "state prompt: BEL を残さない" "$(log)" "$(printf '\007')"
assert_not_contains "state prompt: C1 制御文字を残さない" "$(log)" "$(printf '\302\233')"

reset_log
printf '{"prompt":"%s;bbbb"}' "$(printf 'a%.0s' $(seq 1 79))" | "$CC_STATE" prompt
assert_not_contains "state prompt: 切り詰めた末尾に ; を残さない" "$(log)" "a;"

reset_log
long=$(printf 'あ%.0s' $(seq 1 200))
printf '{"prompt":"%s"}' "$long" | "$CC_STATE" prompt
task_len=$(log | grep -o 'あ' | wc -l | tr -d ' ')
assert_eq "state prompt: 作業内容は80文字で切る" "$task_len" "80"

reset_log
"$CC_STATE" done </dev/null
assert_contains "state done: 完了にする" "$(log)" "@cc_state done"

reset_log
printf '%s' '{"notification_type":"permission_prompt","message":"Claude needs your permission"}' | "$CC_STATE" waiting
assert_contains "state waiting: 許可待ちにする" "$(log)" "@cc_state waiting"

reset_log
printf '%s' '{"notification_type":"idle_prompt","message":"Claude is waiting for your input"}' | "$CC_STATE" waiting
assert_not_contains "state waiting: 放置通知では完了を上書きしない" "$(log)" "@cc_state"

reset_log
printf '%s' '{"message":"Claude is waiting for your input"}' | "$CC_STATE" waiting
assert_not_contains "state waiting: 種別が無くても放置通知は文面で除く" "$(log)" "@cc_state"

reset_log
TMUX_DISPLAY=waiting "$CC_STATE" resume </dev/null
assert_contains "state resume: 許可後は作業中に戻す" "$(log)" "@cc_state working"

reset_log
TMUX_DISPLAY=working "$CC_STATE" resume </dev/null
assert_not_contains "state resume: 作業中なら書き換えない" "$(log)" "set-option"

reset_log
printf '%s' '{"source":"startup"}' | "$CC_STATE" start
assert_contains "state start: 起動時は待機にする" "$(log)" "@cc_state idle"

reset_log
printf '%s' '{"source":"compact"}' | "$CC_STATE" start
assert_not_contains "state start: compact では状態を変えない" "$(log)" "@cc_state"

reset_log
"$CC_STATE" clear </dev/null
assert_contains "state clear: 状態を消す" "$(log)" "set-option -p -u -t %7 @cc_state"

unset TMUX_PANE

# ----------------------------------------------------------------- cc-dash

cat > "$TMUX_FIXTURE" <<'EOF'
api|1|2.1.332|%1|waiting|820|/nonexistent/api|それでお願い|2.1.332|✳ 認証ミドルウェアのテスト追加
api|1|2.1.332|%2|||||zsh|me@host:~/api
api|2|claude|%3|working|988|/nonexistent/api|N+1クエリの調査|2.1.330|⠐ N+1クエリの調査
api|3|zsh|%4|||||zsh|me@host:~/api
api|4|2.1.309|%6|||||2.1.309|✳ 古い会話 | 縦棒入り
api|5|zsh|%7|done|100|/nonexistent/api|終了済みの会話|zsh|me@host:~/api
web|1|claude|%5|done|520|/nonexistent/web|LPの文言修正|claude|Next.js RCE脆弱性対応
EOF

out=$(CC_DASH_NOW=1000 "$CC_DASH" --once 2>&1)
assert_contains "dash: 許可待ちと経過時間" "$out" " 1:claude  🔔 許可待ち 3m"
assert_contains "dash: 話題を次の行に出す（先頭の記号は除く）" "$out" "$(printf '\n   認証ミドルウェアのテスト追加\n')"
assert_contains "dash: 最後の入力をその次に出す" "$out" "   › それでお願い"
assert_not_contains "dash: 作業中の回転記号も除く" "$out" "⠐"
assert_eq "dash: 話題と最後の入力が同じなら1回だけ" "$(printf '%s\n' "$out" | grep -c 'N+1クエリの調査')" "1"
assert_contains "dash: バージョン番号のタブ名は claude と出す" "$out" " 4:claude"
assert_contains "dash: 起動し直す前の Claude も話題を出す" "$out" "   古い会話 | 縦棒入り"
assert_contains "dash: Claude が終了したペインは普通のタブ扱い" "$out" " 5:zsh"
assert_not_contains "dash: 終了済みの状態は出さない" "$out" "終了済みの会話"
assert_not_contains "dash: シェルの端末タイトルは出さない" "$out" "me@host"
assert_contains "dash: 記号なしの話題もそのまま出す" "$out" "   Next.js RCE脆弱性対応"
assert_contains "dash: 作業中（秒）" "$out" " 2:claude  ⏳ 作業中 12s"
assert_contains "dash: Claude のいないタブも出す" "$out" " 3:zsh"
assert_contains "dash: 完了（分）" "$out" " 1:claude  ✅ 完了 8m"
assert_contains "dash: 件数の要約" "$out" "🔔1 ✅1 ⏳1"
assert_eq "dash: セッション見出しは1回ずつ" "$(printf '%s\n' "$out" | grep -c -x -e 'api' -e 'web')" "2"
assert_eq "dash: Claude のいるタブで他ペインは出さない" "$(printf '%s\n' "$out" | grep -c '1:claude')" "2"

out=$(CC_DASH_NOW=8000 "$CC_DASH" --once 2>&1)
assert_contains "dash: 1時間以上は h と m" "$out" "✅ 完了 2h4m"

out=$(TMUX_FAIL=1 "$CC_DASH" --once 2>&1)
assert_contains "dash: tmux サーバーが無いとき" "$out" "tmux"

out=$("$CC_DASH" --status 2>&1)
assert_contains "status: セッション名" "$out" "api"
assert_contains "status: 許可待ちのタブ" "$out" "1🔔"
assert_contains "status: 作業中のタブ" "$out" "2⏳"
assert_contains "status: 完了のタブ" "$out" "1✅"
assert_not_contains "status: Claude のいないタブは出さない" "$out" "3"
assert_not_contains "status: Claude が終了したペインは出さない" "$out" "5"

# ------------------------------------------------------------ cc-dash --menu
# 終わったタブ（許可待ち・完了）を tmux のメニューに並べ、選ぶとそのタブへ移動する

long_topic=$(printf 'あ%.0s' $(seq 1 60))
cat > "$TMUX_FIXTURE" <<EOF
web|1|claude|%5|done|520|/x|t|claude|✳ 古く終わった
api|2|claude|%3|working|988|/x|t|claude|✳ 作業中の件
web|2|claude|%8|done|900|/x|t|claude|✳ 最近終わった #1
api|1|claude|%1|waiting|820|/x|t|claude|✳ 許可待ちの件
web|3|claude|%9|done|100|/x|t|claude|✳ $long_topic
EOF

reset_log
CC_DASH_NOW=1000 "$CC_DASH" --menu >/dev/null 2>&1
menu=$(grep 'display-menu' "$TMUX_LOG")
assert_contains "menu: 許可待ちを先頭に出す" "$menu" "🔔 api:1 許可待ちの件  3m 1 switch-client -t %1"
assert_contains "menu: 完了は最近終わった順" "$menu" "1m 2 switch-client -t %8"
assert_contains "menu: 古い完了はその後" "$menu" "8m 3 switch-client -t %5"
assert_not_contains "menu: 作業中のタブは出さない" "$menu" "%3"
assert_contains "menu: # は tmux 用に ## にする" "$menu" "最近終わった ##1"
assert_eq "menu: 長い話題は30文字で切る" "$(printf '%s' "$menu" | grep -o 'あ' | wc -l | tr -d ' ')" "30"

# セッション名に | があると列がずれる。ペイン ID の列に入った文字列を tmux コマンドにしない
printf 's|1|x|%%1 ; display-message INJECTED|done|900|/x|t|claude|title\n' > "$TMUX_FIXTURE"
reset_log
CC_DASH_NOW=1000 "$CC_DASH" --menu >/dev/null 2>&1
assert_not_contains "menu: ペイン ID の形でない行は項目にしない" "$(log)" "INJECTED"

: > "$TMUX_FIXTURE"
for i in $(seq 1 20); do
  printf 'web|%d|claude|%%%d|done|%d|/x|t|claude|topic\n' "$i" "$i" "$((900 + i))" >> "$TMUX_FIXTURE"
done
reset_log
CC_DASH_NOW=1000 "$CC_DASH" --menu >/dev/null 2>&1
assert_eq "menu: 項目は15件までにする（端末に収まらないと表示されない）" \
  "$(grep 'display-menu' "$TMUX_LOG" | grep -o 'switch-client' | wc -l | tr -d ' ')" "15"

printf 'web|1|claude|%%1|done|900|/x|t|claude|%s\n' "$(printf 'a%.0s' $(seq 1 100))" > "$TMUX_FIXTURE"
reset_log
CC_DASH_NOW=1000 "$CC_DASH" --menu >/dev/null 2>&1
assert_eq "menu: 半角は60文字で切る（全角30文字と同じ幅）" \
  "$(grep 'display-menu' "$TMUX_LOG" | grep -o 'a' | wc -l | tr -d ' ')" "62"

printf 'api|2|claude|%%3|working|988|/x|t|claude|✳ 作業中の件\n' > "$TMUX_FIXTURE"
reset_log
"$CC_DASH" --menu >/dev/null 2>&1
assert_not_contains "menu: 終わったタブが無ければメニューを出さない" "$(log)" "display-menu"
assert_contains "menu: 終わったタブが無いことを知らせる" "$(log)" "display-message"

printf 'a#b|1|claude|%%1|done|900|/nonexistent|\033[31mtask\007|claude|\033]52;c;QUJD\007title\302\2332J\n' > "$TMUX_FIXTURE"
out=$(CC_DASH_NOW=1000 "$CC_DASH" --once 2>&1)
assert_not_contains "dash: 端末に ESC を流さない" "$out" "$(printf '\033')"
assert_not_contains "dash: 端末に BEL を流さない" "$out" "$(printf '\007')"
assert_not_contains "dash: 端末に C1 制御文字を流さない" "$out" "$(printf '\302\233')"
assert_contains "dash: 制御文字を除いた残りは出す" "$out" "title"
out=$("$CC_DASH" --status 2>&1)
assert_contains "status: セッション名の # は tmux 用に ## にする" "$out" "a##b"

# PR の行（gh / git は偽物、同期で取得）
mkdir -p "$WORK/repo"
cat > "$FAKE_BIN/git" <<'EOF'
#!/bin/sh
echo "feat/auth-mw"
EOF
cat > "$FAKE_BIN/gh" <<'EOF'
#!/bin/sh
echo "${GH_JSON:-}"
[ -n "${GH_JSON:-}" ]
EOF
chmod +x "$FAKE_BIN/git" "$FAKE_BIN/gh"
printf 'api|1|claude|%%1|done|900|%s|テスト追加\n' "$WORK/repo" > "$TMUX_FIXTURE"

out=$(XDG_CACHE_HOME="$WORK/cache1" CC_DASH_PR_SYNC=1 CC_DASH_NOW=1000 \
  GH_JSON='{"number":142,"state":"OPEN","reviewDecision":"APPROVED","statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"}]}' \
  "$CC_DASH" --once 2>&1)
assert_contains "pr: 番号・ブランチ・CI・レビュー" "$out" "   └ #142 feat/auth-mw CI ✓ approve済"

out=$(XDG_CACHE_HOME="$WORK/cache2" CC_DASH_PR_SYNC=1 CC_DASH_NOW=1000 \
  GH_JSON='{"number":87,"state":"OPEN","reviewDecision":"REVIEW_REQUIRED","statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"},{"status":"COMPLETED","conclusion":"FAILURE"}]}' \
  "$CC_DASH" --once 2>&1)
assert_contains "pr: CI 失敗とレビュー待ち" "$out" "   └ #87 feat/auth-mw CI ✗ レビュー待ち"

out=$(XDG_CACHE_HOME="$WORK/cache3" CC_DASH_PR_SYNC=1 CC_DASH_NOW=1000 GH_JSON='' "$CC_DASH" --once 2>&1)
assert_contains "pr: PR が無ければブランチだけ" "$out" "   └ feat/auth-mw"

out=$(XDG_CACHE_HOME="$WORK/cache4" CC_DASH_PR_SYNC=1 CC_DASH_PR_TTL=abc CC_DASH_NOW=1000 GH_JSON='' "$CC_DASH" --once 2>&1)
assert_contains "pr: TTL が数値でなくても既定値で動く" "$out" "   └ feat/auth-mw"
assert_not_contains "pr: TTL が数値でなくてもエラーを出さない" "$out" "integer"

# ロック: 取得中（新しいロック）なら重ねて取りに行かず、残留した古いロックなら取り直す
PR_JSON='{"number":5,"state":"OPEN","reviewDecision":"","statusCheckRollup":[]}'
key=$(printf '%s' "$WORK/repo@feat/auth-mw" | cksum | cut -d' ' -f1)
mkdir -p "$WORK/cache5/cc-dash/$key.lock"
date +%s > "$WORK/cache5/cc-dash/$key.lock/at"
out=$(XDG_CACHE_HOME="$WORK/cache5" CC_DASH_PR_SYNC=1 CC_DASH_NOW=1000 GH_JSON="$PR_JSON" "$CC_DASH" --once 2>&1)
assert_not_contains "pr: 取得中のロックがあれば重ねて取らない" "$out" "#5"
echo 1000 > "$WORK/cache5/cc-dash/$key.lock/at"
out=$(XDG_CACHE_HOME="$WORK/cache5" CC_DASH_PR_SYNC=1 CC_DASH_NOW=1000 GH_JSON="$PR_JSON" "$CC_DASH" --once 2>&1)
assert_contains "pr: 残留した古いロックは捨てて取り直す" "$out" "#5 feat/auth-mw"
assert_eq "pr: 取り終えたらロックを消す" "$(ls "$WORK/cache5/cc-dash" | grep -c lock)" "0"
rm -f "$FAKE_BIN/git" "$FAKE_BIN/gh"

# --------------------------------------------------------------- installer

FAKE_HOME="$WORK/home"
mkdir -p "$FAKE_HOME/.claude"
cat > "$FAKE_HOME/.claude/settings.json" <<'EOF'
{"model":"x","hooks":{"UserPromptSubmit":[{"hooks":[{"type":"command","command":"existing"}]}]}}
EOF

HOME="$FAKE_HOME" bash "$INSTALLER" >/dev/null 2>&1
assert_eq "install: 正常終了する" "$?" "0"
settings="$FAKE_HOME/.claude/settings.json"
assert_eq "install: cc-dash を ~/.local/bin に置く" "$(readlink "$FAKE_HOME/.local/bin/cc-dash")" "$CC_DASH"
assert_eq "install: cc-state を ~/.local/bin に置く" "$(readlink "$FAKE_HOME/.local/bin/cc-state")" "$CC_STATE"
assert_eq "install: 既存の設定は残す" "$(jq -r '.model' "$settings")" "x"
assert_eq "install: 既存の hook は残す" "$(jq -r '.hooks.UserPromptSubmit[0].hooks[0].command' "$settings")" "existing"
assert_contains "install: prompt の hook を足す" "$(jq -r '.hooks.UserPromptSubmit[1].hooks[0].command' "$settings")" '"$s" prompt'
for ev in SessionStart PostToolUse Notification Stop SessionEnd; do
  assert_contains "install: $ev の hook を足す" "$(jq -c ".hooks.$ev" "$settings")" "cc-state"
done

before=$(cat "$settings")
HOME="$FAKE_HOME" bash "$INSTALLER" >/dev/null 2>&1
assert_eq "install: 2回目も正常終了する" "$?" "0"
assert_eq "install: 2回流しても増えない" "$(cat "$settings")" "$before"

run_installer_on() { # <settings.json の中身> → 終了コードを echo、ファイルは $BAD_HOME に残す
  BAD_HOME="$WORK/home-$RANDOM$RANDOM"
  mkdir -p "$BAD_HOME/.claude"
  printf '%s' "$1" > "$BAD_HOME/.claude/settings.json"
  HOME="$BAD_HOME" bash "$INSTALLER" >/dev/null 2>&1
  echo $?
}

bad='{"model":"x","hooks":{"Stop":{"hooks":[{"type":"command","command":"keep"}]}}}'
rc=$(run_installer_on "$bad"); BAD_HOME=$(ls -dt "$WORK"/home-* | head -1)
assert_eq "install: hooks の形が想定外なら失敗で終わる" "$rc" "1"
assert_eq "install: hooks の形が想定外ならファイルに触らない" "$(cat "$BAD_HOME/.claude/settings.json")" "$bad"

bad='{"model":"x","hooks":[]}'
rc=$(run_installer_on "$bad"); BAD_HOME=$(ls -dt "$WORK"/home-* | head -1)
assert_eq "install: hooks が配列なら失敗で終わる" "$rc" "1"
assert_eq "install: hooks が配列ならファイルに触らない" "$(cat "$BAD_HOME/.claude/settings.json")" "$bad"

bad='[1,2]'
rc=$(run_installer_on "$bad"); BAD_HOME=$(ls -dt "$WORK"/home-* | head -1)
assert_eq "install: 設定がオブジェクトでなければ失敗で終わる" "$rc" "1"
assert_eq "install: 設定がオブジェクトでなければファイルに触らない" "$(cat "$BAD_HOME/.claude/settings.json")" "$bad"

rc=$(run_installer_on ""); BAD_HOME=$(ls -dt "$WORK"/home-* | head -1)
assert_eq "install: 空ファイルは {} として扱う" "$rc" "0"
assert_contains "install: 空ファイルにも hook を足す" "$(jq -c '.hooks.Stop' "$BAD_HOME/.claude/settings.json" 2>&1)" "cc-state"

LINK_HOME="$WORK/home-link"
mkdir -p "$LINK_HOME/.claude" "$WORK/dotfiles"
echo '{"model":"y"}' > "$WORK/dotfiles/settings.json"
chmod 600 "$WORK/dotfiles/settings.json"
ln -s "$WORK/dotfiles/settings.json" "$LINK_HOME/.claude/settings.json"
HOME="$LINK_HOME" bash "$INSTALLER" >/dev/null 2>&1
assert_eq "install: シンボリックリンクのまま残す" "$(readlink "$LINK_HOME/.claude/settings.json")" "$WORK/dotfiles/settings.json"
assert_contains "install: リンク先の中身を更新する" "$(jq -c '.hooks.Stop' "$WORK/dotfiles/settings.json")" "cc-state"
assert_eq "install: 権限を広げない" "$(ls -l "$WORK/dotfiles/settings.json" | cut -c1-10)" "-rw-------"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
