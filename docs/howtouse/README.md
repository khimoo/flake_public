# 使い方ガイド

この Flake で管理している環境の使い方ドキュメント。各行は文書の目的だけを示す。

## 目次

| カテゴリ | 概要 | ドキュメント |
|----------|------|-------------|
| 文書整備 | 使い方・設計文書と索引を整える手順 | [documentation.md](./documentation.md) |
| 検証 | 変更範囲に応じた検証の選び方と `check.sh` | [validation.md](./validation.md) |
| 利用目的ごとの設定 | 利用目的の選択、コンポーネント定義の追加、変更の範囲の表示 | [purpose-config.md](./purpose-config.md) |
| purposes 単独利用 | 十分条件から NixOS の設定と検査を生成する | [purposes.md](./purposes.md) |
| ユーザー管理 | ユーザーの追加と権限、利用目的別の利用ユーザー | [users.md](./users.md) |
| 日本語フォント | Linux と Wine・Proton で日本語の字体を使う | [japanese-fonts.md](./japanese-fonts.md) |
| MUSA Studio | Windows 版を専用 Wine で起動する | [musa.md](./musa.md) |
| SSH 鍵と private repo | 鍵の配布と更新、private repo の clone と更新 | [private-repo-clone.md](./private-repo-clone.md) |
| 短命 GitHub トークン発行 | GitHub App から 1 時間失効トークンを発行する手順 | [gh-oneshot-token.md](./gh-oneshot-token.md) |
| Gemini Decisions API CLI | 端末やスクリプトから `gemini-decision-1` の確率判定を呼ぶ手順と設計 | [gemini-decisions.md](./gemini-decisions.md) |
| 外部からのエージェント呼び出し | Tailscale 使い捨て接続と限定 SSH 窓口で t3 / hermes を呼ぶ手順 | [remote-agent-dispatch.md](./remote-agent-dispatch.md) |
| マシン間 SSH | マシン間の接続とマシンの追加・廃棄 | [machine-ssh.md](./machine-ssh.md) |
| リモートビルド | ビルドをデスクトップに回す方法 | [remote-build.md](./remote-build.md) |
| GCE オフロード | Google Cloud 上の NixOS VM へビルドや xsaved を移し、ローカルへ戻す手順 | [gce-offload.md](./gce-offload.md) |
| GCS キャッシュ公開 | ビルド済み NixOS クロージャを署名して GCS に公開する手順 | [gce-cache-publish.md](./gce-cache-publish.md) |
| Tailscale | LAN の外からデスクトップを使う方法 | [tailscale.md](./tailscale.md) |
| 損失の多い回線での通信 | BBR、DNS over TLS、自分用サーバ経由のプロキシの切り替えと確認 | [home-network.md](./home-network.md) |
| sshfs | 外出先からデスクトップのファイルを sshfs で編集する方法 | [sshfs.md](./sshfs.md) |
| 会社PCの NixOS-WSL | 会社 PC の WSL の導入と運用 | [wsl.md](./wsl.md) |
| ディスク階層構成 | 2 層ディスクの subvol とマウント | [disk-tiering.md](./disk-tiering.md) |
| Niri | デスクトップの操作、設定の反映、ログの確認 | [niri.md](./niri.md) |
| オーバーレイ | `Super` 単押しで開く、ハブとアプリを置いたオーバーレイの操作と設定 | [overlay.md](./overlay.md) |
| Dev モード | Neovim・Niri 等の設定を Nix store とローカル checkout で個別に切り替える手順と設計 | [dotfiles-mode.md](./dotfiles-mode.md) |
| GUI アプリ | GUI アプリの追加・削除の変更箇所 | [gui-apps.md](./gui-apps.md) |
| ブラウザ | Firefox、Zen、Brave、Chrome の拡張機能、pref、同期の管理 | [browsers.md](./browsers.md) |
| 定期実行の失敗の通知 | ユーザーの定期実行が失敗したときの通知と確認 | [failure-notify.md](./failure-notify.md) |
| デスクトップの Windows VM | Windows VM の起動と操作 | [windows-vm.md](./windows-vm.md) |
| 音声 | 通話用エコーキャンセルの選択と確認 | [audio-echo-cancel.md](./audio-echo-cancel.md) |
| TwinDesk | PC と Android の接続と更新 | [twindesk.md](./twindesk.md) |
| JJazzLab | 伴奏生成アプリの音の確認とバージョンの上げ方 | [jjazzlab.md](./jjazzlab.md) |
| CLI ツール | シェル環境と CLI ツール | [cli-tools/README.md](./cli-tools/README.md) |
| kitty | 端末の操作 | [cli-tools/kitty.md](./cli-tools/kitty.md) |
| Neovim | Neovim のプラグインとキー操作 | [neovim/README.md](./neovim/README.md) |
| キーボードのレイヤー | キーの割り当てを調べる手順 | [keyboard-layers.md](./keyboard-layers.md) |
| 共通 devShell | 共通 devShell をプロジェクトから使う方法 | [devshells.md](./devshells.md) |
| cargo のビルドの優先度 | cargo が低い優先度で動いているかの確認と設計 | [cargo-build-slice.md](./cargo-build-slice.md) |
| cargo のコンパイルキャッシュ | worktree 間での依存クレートの再利用と確認 | [cargo-sccache.md](./cargo-sccache.md) |
| Inkscape | 新規文書の既定の色の管理 | [inkscape.md](./inkscape.md) |
| Blender | GPU バックエンド、Cycles の GPU、起動中の GameMode、CPU の boost の確認と性能の計測 | [blender.md](./blender.md) |
| Graphify | コードと文書の探索 | [graphify.md](./graphify.md) |
| エージェント設定（Claude Code / Codex） | エージェントの設定の管理と変更 | [agent-config.md](./agent-config.md) |
| T3 Code と pstack-t3 | 重いコーディング作業をエージェントに分担させる常駐サーバと手順スキル | [t3code.md](./t3code.md) |
| aiboard（AI 住人掲示板） | ローカル AI 掲示板のサーバ常駐、クライアント接続、プロファイル同期 | [aiboard.md](./aiboard.md) |
| ローカル LLM（PolyStrata Qwen4 / Colab Glimmer） | 同じマシンで動かす Qwen4 API、Colab Glimmer 優先フォールバックルーター、エージェント接続、GPU の共用 | [local-llm.md](./local-llm.md) |
| Codex のサブエージェント設定 | サブエージェントの無効化の確認と復帰 | [codex-subagents.md](./codex-subagents.md) |
| LLM Wiki | LLM Wiki の運用 | [llm-wikis.md](./llm-wikis.md) |
| memex の Drive 同期 | 本棚・机・添付の同期と復元 | [memex-drive-sync.md](./memex-drive-sync.md) |
| memex の旧バックアップ | Memex-Archive から以前の資料を取り出す | [memex-sync-migration.md](./memex-sync-migration.md) |
| Vault の骨格を編集する | Memex の Dev モードで編集する手順 | [memex-vault-skeleton.md](./memex-vault-skeleton.md) |
| Minecraft バックアップ | インスタンスのバックアップと復元 | [minecraft-backup.md](./minecraft-backup.md) |
| Library と Book Map | 本棚・机・QUADERNO の同期と復元 | [quaderno.md](./quaderno.md) |
| X のいいねとブックマークの保存 | いいねとブックマークの保存と意味検索、定期実行 | [xsaved.md](./xsaved.md) |

## 関連

- 設計判断・実装方針は [docs/architecture/](../architecture/README.md) を参照
