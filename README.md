# darkpower

- linux
  - zsh
    - zsh compinit
    - oh my zsh
  - ~~vim8~~
  - neovim
    - dein
  - tmux
  - pyenv
  - rbenv
  - nodebrew
  - nvm
  - direnv

## cc-dash（Claude Code の状態ダッシュボード）

全 tmux セッションの Claude Code について、タブごとの作業内容・状態（作業中 / 完了 / 返事待ち / 許可待ち）・PR の状況を一覧する。

- 💬 返事待ち: Claude の最後の発言が質問や依頼で終わっているもの。文面から推定するので、外れることもある
- ⏰ 放置: 24時間以上動いていないもの。古い順に1件1行で一番上へまとめる（時間は `CC_DASH_STALE_HOURS` で変えられる）

```
bash scripts/install-cc-dash.sh   # ~/.local/bin へのリンクと Claude Code の hooks 追記
tmux source-file ~/.tmux.conf     # Claude のタブ名に会話の話題を出す
cc-dash                           # 細い端末ウィンドウで開きっぱなしにする
```

- `bin/cc-state`: Claude Code の hook から呼ばれ、tmux のペインに状態を書く
- `bin/cc-dash`: 状態を読んで一覧する（`--once` で1回だけ、`--status` でステータスバー用の1行）
- `prefix + g`: 終わったタブ（許可待ち → 返事待ち → 完了の順）のメニューを出し、数字キーか Enter でそのタブへ移動する
- 必要なもの: `tmux` 3.2 以上、`jq`。`gh` があれば PR の行も出る
- hooks は Claude Code を起動し直したセッションから効く
- テスト: `bash tests/cc-dash.test.sh`
