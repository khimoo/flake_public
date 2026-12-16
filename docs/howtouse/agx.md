# agx（Gemini Web の利用枠をエージェントから使う）

実装: [use_agx.star](../../config/elements/use_agx.star) / [packages/agx](../../packages/agx/default.nix) / [check](../../tests/elements/use_agx.nix)

[agx](https://github.com/xsser/agx) は、ブラウザでログインした Gemini Web の利用枠を、MCP サーバ、Antigravity の `/gemini-web*` サブエージェント、OpenAI・Anthropic 互換のローカル gateway として使えるようにする CLI。
利用目的 `use_agx` を選んだユーザーに、`agx` コマンドと Antigravity 用プラグイン `~/.gemini/config/plugins/agx-relay` が入る。
`antigravity_cli` と `google_chrome` も一緒に入る。対象は x86_64 Linux。

## 適用後の確認

ユーザーが通常の環境適用（switch）をしたあとで、版とプラグインの配置を確認する。

```sh
agx --version                                   # 1.2.0
ls -l ~/.gemini/config/plugins/agx-relay        # /nix/store/...-agx-1.2.0/share/agx/agx-relay へのリンク
```

## 初回ログイン

Google のログイン状態は、agx 専用の Chrome プロファイル（`~/.config/agx/cdp-profile`）に置く。
普段使う Zen Browser や Chrome のプロファイルとは分かれる。

```sh
agx login --cdp-login --browser chrome
```

表示された Chrome の窓で Google にログインして閉じる。
以後、セッションが切れると agx がこのプロファイルを使ってヘッドレスの Chrome で自動更新する。
更新に失敗したと表示されたら、同じコマンドでログインし直す。
状態は `~/.config/agx/` に保存される。

## Antigravity で使う

Antigravity（`agy`）のチャット入力欄で `/gemini-web` と入力し、候補から選ぶ。
`/gemini-web-<モデル>` で Gemini Web へ転送するサブエージェントに切り替わり、`/gemini-web-off` で元のモデルに戻る。
候補は `/gemini-web-carbon`、`/gemini-web-neon`、`/gemini-web-hydrogen` で、ビルド時に作った標準の一覧なので、アカウントで使えないモデルが含まれることがある。

## Claude Code を Gemini Web で動かす

```sh
agx launch claude
```

agx はローカル gateway（既定 `127.0.0.1:18080`）をデーモンとして起動し、`CLAUDE_CONFIG_DIR=~/.config/agx/harnesses/claude` と Anthropic 互換の接続先を設定して `claude` を起動する。
この Claude Code は Anthropic にリクエストを送らないので、普段の Claude Code の利用枠を消費しない。
普段の `~/.claude` の `settings.json`（プラグインやフック）、`CLAUDE.md`、会話履歴、OAuth ログインは読まれない（`skills`、`commands`、`agents` のみリンクされる）。
起動前に接続先だけ確かめるときは `agx launch claude --dry-run` を使う。

## 更新と除去

更新するときは [packages/agx/default.nix](../../packages/agx/default.nix) の `version`、`rev`、`hash` を新しいリリースに合わせる。
[検証ガイドの単体 build](validation.md#対象別の確認手順) で `./packages/agx` をビルドし、installCheck を通してから `bash scripts/check.sh` を実行する。
installCheck はプラグイン内の MCP 設定とフックが Nix store の `agx` と `python3` を指していることを確かめるので、配布元が生成物の形式を変えると失敗する。

除去するときは、ホストの TOML（[nixos-desktop](../../config/hosts/nixos-desktop.toml)、[nixos-spin713](../../config/hosts/nixos-spin713.toml)）の `purposes` から `use_agx` を外し、ユーザーが switch する。
プラグインのリンクと `agx` コマンドは消える。
ログイン状態とアカウントを含む `~/.config/agx/` は残るので、不要なら手で削除する。

## 設計

配布元の [xsser/agx v1.2.0](https://github.com/xsser/agx/tree/cf9a046050dd5c9446b193e6bcb0d0b86148cc22) を rev で固定し、配布元の `install.sh` は使わない。
ビルド時に `agx mcp-agent build` で `agx-relay` プラグインまで生成する。
アカウント状態のない `AGX_HOME` で生成するので結果は毎回同じになり、ネットワークにも接続しない。
代わりに `/gemini-web*` の候補はアカウントごとの調整がない標準のものになる。
生成物は PATH 上の `agx` と `python3` を探して起動するため、MCP 設定とフックのコマンドを Nix store のパスに書き換えている。
GUI や MCP クライアントの最小の PATH でも起動できるようにするためである。

MCP サーバはプラグインの中の `mcp_config.json` にだけ登録する。
配布元の `agx mcp-agent install` はグローバルの `~/.gemini/config/mcp_config.json` にも `agx` を登録するが、プラグインの MCP と同じサーバが二つ起動するので登録しない。

agx の Tailscale Funnel 公開機能（`agx mcp-http funnel on`）は使わない。
この機能はホストの Funnel 設定の 443 番にパスを追加する。
nixos-desktop では [外部からのエージェント呼び出し](remote-agent-dispatch.md) が同じ 443 番の Funnel 設定を使っており、`tailscale funnel ... off` などの操作が互いの公開を変えてしまうためである。

`/gemini-web*` のフックは、サブエージェントの対応表をローカルの `~/.config/agx/mcp_relays` から読む。
このため一台に集約してリモートから呼ぶ構成にはせず、`use_agx` を選んだ各ホストでそれぞれ `agx` を動かす。
ログインも各ホストで行う。

プラグインは Home Manager の `home.file` で `~/.gemini/config/plugins/` に置き、agents-private の live symlink（エージェント設定の共有ディレクトリ）には何も書かない。
agents-private は全エージェントが共有する設定で、編集した時点で全ホストに作用するためである。
