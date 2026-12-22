# nixos-unstable からの部分的な差し替えの設計

input: `flake.nix` の `nixpkgs-unstable`（利用者は [twindesk](../howtouse/twindesk.md) と [unstable-packages.nix](../../overlays/unstable-packages.nix)）

## 対象を絞った overlay で差し替える

この flake は nixpkgs を `nixos-26.11` に固定している。安定チャンネルは分岐した後の新機能を取り込まないので、更新の速いパッケージほど上流との差が開く。
差し替えが要るときは、`nixpkgs-unstable` の対象のパッケージだけを overlay で差し替える。

対象にする基準は、「安定チャンネルの版のままだと機能が動かず、unstable では直っている」こと。単に新しいほうがよいという理由では足さない。
外部のサービスのクライアントがサーバーの変更に追いつけない場合と、安定チャンネルの版に既知のバグがあって上流で直っている場合がこれに当たる。

- 利用側は `pkgs.tinymist` と書くだけで、どのチャンネルから来たかを知らずに済む。取得元を変えても利用側は変わらない
- overlay は [overlays/all.nix](../../overlays/all.nix) が一つのリストにまとめ、flake.nix の nixpkgs 設定（`nixosConfigurations` と `devShells`）とテストの fixture（[tests/](../../tests/)）の両方が同じリストを読むので、どこで評価しても同じパッケージになる
- `overlays/default.nix` とはファイルを分ける。あちらは上流で直ったら消す一時的なパッチの置き場で、こちらは安定チャンネルが追いついたら外す差し替えなので、消す契機が違う

代償として、nixpkgs を 2 つ評価する時間とメモリがかかり、closure に unstable の stdenv の依存が別に載る。

全体を unstable に上げる案は退けた。home-manager が安定版の release ブランチに固定されていて master へ道連れになること、`follows` している小さな input（claude-history、memex-nix）が nixpkgs の破壊的な変更に追いつけるか読めないこと、musnix がリアルタイムオーディオのためにカーネルの設定に踏み込んでいることが理由。

## 今の対象

[overlays/unstable-packages.nix](../../overlays/unstable-packages.nix) で次を差し替えている。素の `legacyPackages` には `nixpkgs.config`（`allowUnfree` など）が反映されないので、`import inputs.nixpkgs-unstable` に `prev.config` を渡して読む。

- `xdg-desktop-portal-cosmic`: nixos-26.11 の 1.11.0 では Niri 上の画面共有が `ext_image_copy_capture_session_v1` の `duplicate_frame` エラー（`create_frame sent before the previous frame was destroyed`）で 1 フレーム目以降止まりポータルが落ちる（[pop-os/xdg-desktop-portal-cosmic#384](https://github.com/pop-os/xdg-desktop-portal-cosmic/issues/384)）。PR #408 を含む 1.12.0 で修正済み。nixos-26.11 に 1.12.0 以降が入ったら外す

## AI エージェントは llm-agents.nix から取る

Claude Code、Codex、Antigravity CLI（agy）は、サーバーの更新に追従するため [llm-agents.nix](https://github.com/numtide/llm-agents.nix) から取る。Hermes Agent と Hermes Desktop は nixpkgs に無いので、同じ llm-agents.nix から取る。取得元をまとめ、個別の版・URL・ハッシュの保守を上流に任せる。[専用 overlay](../../overlays/llm-agents.nix) がこの5つだけを llm-agents.nix のパッケージにするので、利用側は `pkgs.codex` などを使える。

Codex のビルド済みバイナリを使うため、llm-agents の nixpkgs を `follows` で差し替えず、上流の `packages.${system}` を直接使う。依存関係まで上流と同じ固定に保つことで、各 OS・CPU 向けのキャッシュとストアパスが一致する。代わりに、上流用の nixpkgs の評価と依存が増える。Claude Code にプラグイン用の Node.js を追加する [ラッパー](../../overlays/claude-code-node.nix) は、このパッケージの外側に重ねる。

[llm_agents コンポーネント](../../props/agents/llm_agents.home.nix) は、AI ツールを選んだホストとユーザーに Numtide のキャッシュを設定する。[共通モジュール](../../props/agents/llm-agents-cache.nix) が、固定した上流ソースの `nixConfig` から URL と署名鍵を読む。AI ツールを選ばない環境には追加しない。NixOS では daemon に、Home Manager 単独ではユーザーの Nix 設定に反映する。管理者が別に運用する daemon を使う場合は、そちらにもキャッシュの利用許可が必要になる。

Codex は上流でソースからビルドされる。対応するキャッシュがあれば完成品を取得し、なければビルドが必要になる。非力な端末からのビルドは、既存の [リモートビルド](remote-build.md) の設定に従う。

確認した上流は [`733d5b0`](https://github.com/numtide/llm-agents.nix/tree/733d5b0fa81d5aad7c623dca8d8170ce411fba1d)。自動更新は GitHub Actions が UTC 0・4・18・21 時に新版を調べ、定義を更新する PR を取り込む処理である。手元で使う版は `flake.lock` のコミットに固定される。`nix flake update llm-agents` で固定を更新し、検証後に rebuild して反映する。更新前の設定と lock を Git で復元すれば、元の版を再び指定できる。

## 以前の対象から分かっていること

nixos-25.11 の間は neovim と tree-sitter を、nixos-26.05 の間は tinymist と graphify を差し替えていた。26.05 は neovim 0.12.4 と tree-sitter 0.26.8 を、26.11 は tinymist 0.15.12 と graphify 0.9.91 を持つので外した。安定チャンネルの版を下げるときは、次の制約がある。

- kitty の `scrollback_pager` を Neovim に向ける設定（[kitty.md](./kitty.md#スクロールバック)）は 0.12 以降でしか動かない。0.11 の `nvim_open_term` は、stdin から読み込んだ行を端末へ転送しないので、画面が空になる（[neovim#33720](https://github.com/neovim/neovim/pull/33720) で転送するように変わった）
- tinymist は 0.15 以降が要る。0.14 は partial rendering を有効にすると範囲外のページを SVG ではなく canvas で描き、プレビューをクリックしてもエディタへ飛べない（[issue #2267](https://github.com/Myriad-Dreamin/tinymist/issues/2267)、PR #2269 で修正）
- graphify は 26.05 以前の安定チャンネルに無い（[graphify.md](../howtouse/graphify.md#設計)）
- Neovim 0.12 では nvim-treesitter の master ブランチが使えず（0.11 で directive に渡る `match` が `table<integer, TSNode[]>` に変わったのに追随していない）、後継の main ブランチはパーサーの導入に tree-sitter の CLI 0.26.1 以上を要る（main の `lua/nvim-treesitter/health.lua` の `TREE_SITTER_MIN_VER`）

## 見直す条件

- NixOS のリリースを上げたら、差が縮んだ対象を外して安定チャンネルに戻す
- twindesk が `nixpkgs-unstable` を使わなくなり、差し替える対象も無ければ、input を消す
- 対象を増やすときは、上の基準に照らす
