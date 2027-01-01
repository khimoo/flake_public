# 会社 PC の NixOS-WSL の設計

使い方: [会社 PC の NixOS-WSL](../howtouse/wsl.md)
実装: [default.nix](../../hosts/nixos-work-wsl/default.nix)、[hardware.nix](../../hosts/nixos-work-wsl/hardware.nix)、[isolation.nix](../../hosts/nixos-work-wsl/isolation.nix)

会社の Windows PC の NixOS-WSL を、`sudo nixos-rebuild switch --flake .#nixos-work-wsl` 一回で Home Manager まで揃うホストにする。
このホストは会社 PC の中で完結させ、個人の秘密と自宅のマシンへの接続経路を持たせない。

## 自宅への接続経路と秘密を持たせない

`ssh_server`、`ssh_route`、`tailscale`、`remote_build` を選ばず、`lan_ssh_key` が入る利用目的も選ばない。会社 PC から `ssh desktop-ts` のように自宅のマシンへつながる経路を作らない。
自分用サーバのクライアントは `ssh_route` が `tailscale` を十分条件に持つので、次の節の検査で止まる。
自宅のデスクトップでビルドできないので、ビルドは WSL の中で完結させる。

age 鍵は置かない。この flake の age 鍵は 1 本で、同じ鍵から GitHub の `git_ssh_key` と自宅へログインする `lan_ssh_key` も復号できる（[.sops.yaml](../../.sops.yaml)）。そのため Gemini の API キーもない。

Git の identity はこのリポジトリに書かない。会社の GitHub アカウントを公開リポジトリに書くと、`khimoo` と勤務先の結び付きが公開される。
Git は Home Manager の `~/.config/git/config` と `~/.gitconfig` の両方を読むので、会社の identity は `~/.gitconfig` に手で書けばよい。
ただし `~/.gitconfig` がないと `git config --global` は読み取り専用の `~/.config/git/config` に書こうとして失敗する（Git 2.51.2 の `git-config(1)` の `--global`）。

`khimoo` の push 権限を持つ認証情報も置かない。WSL の仮想ディスクは Windows のファイルで、会社の管理ツールや管理者から読める。flake_public は HTTPS で clone して pull だけをし、変更はすべて自宅で行う。

ホスト名は既存の `nixos-desktop`、`nixos-spin713` に合わせて `nixos-` で始め、`work` で会社の機械であることを示す。`pomu-wsl` や `nixos-wsl` では個人の WSL と区別がつかない。

## 持ち込んではならないものは評価で止める

利用目的は右辺をたどって広がるので、選んだ人が気づかないうちに秘密や接続経路が入ることがある。[isolation.nix](../../hosts/nixos-work-wsl/isolation.nix) は、利用目的を足した後の構成を調べ、次のどれかが入っていれば評価を止める。ホストのファイルが利用目的によらず読み込むので、選択では外せない。

- sshd、Tailscale、自宅へのリモートビルド
- 秘密の復号
- 非公開リポジトリの自動の clone（`clone-repos` は持ち主の GitHub の鍵を使う）
- 持ち主の Git の identity
- ssh の設定に書かれた、自宅へログインする鍵（`id_lan`）と持ち主の GitHub の鍵（`id_github`）
- Hermes、Pi、OpenCode の設定と、返信の書き直し（claudish）に書かれた、自宅のモデル（`llm.home.arpa`）と Colab（`colab-glimmer`）

秘密、clone、identity、モデルは、そのホストの Home Manager の全ユーザーについて調べる。
設定 repo を読むだけの deploy key（`id_agents_private`）は、`khimoo` の権限と切り離せるので許す。

検査が見るのは評価した構成だけである。手で置いた鍵、`~/.ssh/config`、`~/.gitconfig`、CLI のログインは見えないので、[使い方](../howtouse/wsl.md#この-pc-に配置してはならないもの)に書いて運用で守る。

## 自分用のエージェント設定は既定で置かない

会社に Claude や Codex の公認のアカウントはない（2026-10-14 時点）。個人のアカウントを業務で使うと、会社のコードが契約のない外部のサービスへ送られ、個人のプランでは設定によって学習にも使われる。
認証情報は会社から読めるディスクに残り、会話の履歴を通じて業務の内容が個人のアカウントに溜まる。
使わないのに agents-private を置くと、その中身が会社から読めるリスクだけが残るので置かない。

`claude` のコマンドは `local_hermes` と一緒に入り、`local_ai_agents` を選ぶと `codex` も入るが、コマンドがあるだけでは何も送られない。どのアカウントでログインするかは assertion で強制できないので、使い方の文書に書いて運用で守る。

### ローカルのモデルで AI エージェントを使うとき

会社 PC の中で動くモデルを使えば、会社のコードを外部のサービスへ送らずに済む。そのための利用目的が [local_ai_agents](../../props/agents/agents.dsl) で、Claude Code、Codex、Hermes、T3 Code、agents-private の追従をまとめて入れる。Tailscale、age 鍵、自宅のサーバを使わないので、上の検査を通る。
Hermes の Web 検索だけは、検索語と開く URL を Tavily などの外部のサービスへ送る（[hermes.nix](../../props/agents/hermes.nix) の `web`）。
`local_ai_agents` を選ぶと agents-private の中身が会社から読めるようになるので、既定では Hermes だけを `local_hermes` と `hermes_desktop` で選ぶ。この 2 つは agents-private を置かない。

- 個人用 PC の `use_ai_agents` は使えない。右辺の `agent_config` が持ち主の GitHub の鍵で clone し、`t3code` が自宅のモデルへの経路を要求するため、検査で止まる。
- T3 Code は、モデルの接続先を持たない `t3code_standalone` と、自宅のモデルを足す `t3code` に分けた。モデルの宣言（`local.llm.providers`）が空なら、Pi と OpenCode の設定は作らない。
- pstack の役割の表（`roles.json`）は共有しない。設定 repo の表は自宅のモデルを役に割り当てているので、会社 PC では手元の表を使う（`local.t3code.shareRolesWithRepo`）。
- Hermes は `local_hermes` で動かす。`serve_hermes` と違い、Webapp と秘密がなく、待ち受けは loopback だけになる。2 つは同じ `/etc/hermes/config.yaml` を書くので、同じホストで両方を選ぶと評価が止まる。

### agents-private を deploy key で読むとき

agents-private は `follow_agent_config` が読み取り専用の deploy key で追従する。設定を変えるときは次の判断を引き継ぐ。

- deploy key は GitHub に repo ごとに登録する鍵で、`khimoo` の権限と切り離せる。代わりに agents-private の中身（指示、設定、`decisions/` の履歴）は会社から読める
- deploy key は `github.com` ではなく、別名のホスト `github-agents-private`（[follow_agent_config.nixos.nix](../../props/agents/follow_agent_config.nixos.nix)）に結び付け、clone の URL を `git@github-agents-private:khimoo/agents-private.git` にする。GitHub は最初に認証が通った鍵でアカウントを決めるので、`github.com` 全体に deploy key を使うと、会社のリポジトリへの接続まで deploy key で認証されて失敗する
- この別名は `/etc/ssh/ssh_config`（NixOS の `programs.ssh.extraConfig`）に書く。Home Manager の `programs.ssh` を使うと `~/.ssh/config` が読み取り専用になり、会社の設定を書けなくなる
- 会社の鍵を `~/.ssh/config` の `Host *` に書くと分離が崩れる。OpenSSH は `~/.ssh/config` を先に読み、一致したブロックの `IdentityFile` をすべて候補に足すので（OpenSSH 10.3p1 の `ssh_config(5)`）、`github-agents-private` への接続でも会社の鍵が先に試される。会社の鍵は `Host github.com` に限って書く。ブロックの一致は `HostName` で置き換える前の名前で判断されるので、`github-agents-private` は `Host github.com` に一致しない。これはリポジトリから強制できないので、[使い方](../howtouse/wsl.md#ローカルのモデルで-ai-エージェントを使う)の手順で `ssh -G github-agents-private` を実行して確かめる

## 既定のユーザー `nixos` を使う

Home Manager のモジュールは、パスを `home.homeDirectory` から組み立てる。`/home/pomu` を直接書いているのは desktop と spin713 のホスト設定だけ。
ユーザー名を `pomu` に変えても、ほかのマシンと絶対パスが揃うだけで、作った後の NixOS-WSL でユーザー名を変えるには `nixos-rebuild boot` と WSL の再起動が要る。

## WSL に要る設定だけを選ぶ

NixOS-WSL のモジュールは、platform の設定としてホストの `hardware.nix` が import する。ほかのホストと同じ運用（時刻帯と locale、Nix store の手入れなど）と管理者の権限は、[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択で選ぶ。物理マシン用のブート、NetworkManager、マシン間 SSH は選ばない。ホストの種類による分岐を共通処理に散らさず、ホストが要るコンポーネントを選ぶ。

ほかのホストのアカウントと揃えて、WSL でも `network_manager_access` を選び、networkmanager グループを指定する。NixOS はグループの側からメンバーを数えるので（`elem config.name u.extraGroups`、nixos-25.11 の `users-groups.nix`）、定義されていないグループは無視される。

[NixOS-WSL の設定](https://github.com/nix-community/NixOS-WSL/blob/6a2ea98aec4075b2f2c255c75727f77fee7783ff/modules/wsl-distro.nix#L175-L191) が既定ユーザーを `wheel` に追加し、既定で `wheel` にパスワードなしの `sudo` を許す。この条件では既定ユーザーは Nix daemon の `trusted-users` にも入る。このホストでは上流の設定を維持しているため、管理者の規則を外してもこの権限は残る。

## Home Manager の個人設定を読まない

`nixos` ユーザーは、持ち主の値（`hosts/owner.nix`）を使うコンポーネント（`git_identity`、`personal_files`、`agent_config` など）を選ばないので、持ち主の値を受け取らない。`khimoo` の Git の identity、Gemini の秘密、`antigravity-cli`、agents-private の設定は入らない。
ユーザーの利用目的も [hosts/purposes.dsl](../../hosts/purposes.dsl) の選択で選ぶ。土台は `wsl_default_user` と `gui` で、Niri とログイン画面（greetd）は入れない。`wsl_default_user` は、選んだユーザーを WSL の既定のログインユーザーにする。二人が選ぶと評価が止まる。作業のための利用目的は、AI を使わずにプログラムを書く `programming_without_ai`、ng で編集する `gui_editing`、日本語を打つ `japanese_input_wslg`、手元のモデルで Hermes を動かす `local_hermes` と `hermes_desktop`、このホストの設定を管理する `etc_nixos_link` だけにする。ほかに、管理とネットワークの権限の規則を選ぶ。AI エージェントのコンポーネント（`use_ai_agents`）を入れる `programming` は[選ばない](#自分用のエージェント設定は既定で置かない)。AI エージェントは [Hermes だけを選び](#ローカルのモデルで-ai-エージェントを使うとき)、ほかも使うときは `programming_without_ai` に `local_ai_agents` を足す。`programming_without_ai` は右辺の `use_uv` から、uv と nix-ld と uv の設定をまとめて入れる。自宅への接続経路を持たせない決まりは、`hosts/purposes.dsl` の nixos-work-wsl の選択に `ssh_server`、`connect_ssh`、`tailscale`、`remote_build`、自分用サーバのクライアントを書かないことで守る。ほかの利用目的を通して入ったときは、[検査](#持ち込んではならないものは評価で止める)が評価を止める。
checkout の場所は既定の `~/sagyo/flake_public` のまま（[checkout.nix](../../props/editor/checkout.nix) の既定値）。Neovim の設定がこのパスへの symlink なので、WSL でも同じ場所に clone する。

## ローカルのモデルを Windows の NVIDIA ドライバで動かす

使い方: [ローカルのモデルを動かす](../howtouse/wsl.md#ローカルのモデルを動かす)
実装: [local_llm_wsl.nixos.nix](../../props/agents/local_llm_wsl.nixos.nix)、[polystrata.nixos.nix](../../props/agents/polystrata.nixos.nix)

- **`local_llm` と規則を分ける。** `local_llm` は、AMD の GPU、GPU Queue、Gemma 4 をまとめて要求する。この PC にはどれも要らない。パッケージとサービスの定義は共有し、違う値だけを `local_llm_wsl` が渡す。
- **GPU Queue を使わない。** GPU Queue は、空いている VRAM を amdgpu のカウンタから読むので、NVIDIA の GPU では動かない。この PC で GPU の計算をするのも PolyStrata だけなので、順番を取る相手がいない。窓口を置かず、PolyStrata が 8080 番で直接待つ。
- **`wsl.useWindowsDriver` を使わない。** Windows のドライバが `hardware.graphics.extraPackages` に入り、kitty と ng の描き方まで変わる（[次の節](#gui-アプリを-wslg-で表示する)）。ドライバのある `/usr/lib/wsl/lib` は、`polystrata` のサービスの `LD_LIBRARY_PATH` にだけ渡す。
- **会話の KV キャッシュを VRAM に置く。** 自宅のデスクトップは、ドライバが固定した RAM に置いて VRAM を空ける（`--kv-block-cache`）。WSL のドライバが固定できる RAM は約 1 GiB に限られるので、65,536 トークン分の約 680 MiB を断られるおそれがあり、断られるとエンジンは起動しない。

VRAM が 6 GB の GPU は、上流が確かめた範囲の外にある。上流が Qwen4 を測った NVIDIA の GPU は 8 GB 以上である（PolyStrata `v0.2.20-poly.18` の `docs/models/qwen4.md`）。同じ RTX 2060 6 GB では、Windows の上で、これより大きい量子化（IQ4_XS）が KV キャッシュをすべて VRAM に置いて 65,536 トークンの設定で動いたという利用者の報告がある（同じ版の `docs/bench-results/2026-12-19-rtx2060-windows`）。WSL での動作はまだ確かめていない（2027-01-02）。

## GUI アプリを WSLg で表示する

会社 PC でも自宅と同じ kitty と Neovim で作業するため、[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択で `gui` を選ぶ。
kitty は Windows 向けの配布物がないので WSL の中で動かし、WSLg で表示する。`wsl.startMenuLaunchers` で `.desktop` ファイルを Windows のスタートメニューに並べる。
NixOS-WSL の activation は、ユーザーのアプリの一覧（`/etc/profiles`）が新しくなる前に `.desktop` ファイルを写すので、`/etc` の更新を待たせている（[windows.dsl](../../props/windows/windows.dsl) の `windows_start_menu`）。

2026-10-14 に会社 PC で確かめたこと:

- WSLg が使え、`WAYLAND_DISPLAY=wayland-0` と `DISPLAY=:0` が設定されている
- NixOS-WSL が `hardware.graphics.enable` を有効にしているので、mesa のソフトウェア描画で kitty が表示され、Windows とのコピーと貼り付けは双方向に動く
- Windows の IME では kitty に日本語を入力できない

日本語は、kitty、Hermes のデスクトップアプリ、ng（GUI の Neovim）のどれでも、fcitx5 と Meltype で入力する（`japanese_input_wslg`）。
WSLg は Windows の IME を Linux のアプリに渡さない（[microsoft/wslg#9](https://github.com/microsoft/wslg/issues/9)）ので、WSL の中で fcitx5 を動かす。
WSLg の Weston は、IME のプロトコルの text-input-v3 を持たない。そこで、アプリごとに別の経路で fcitx5 につなぐ。

- ng が使う SDL3 は、Wayland のまま D-Bus でつなぐ（SDL 3.4 の `Wayland_StartTextInput`・`SDL_IME_Init`）。
- kitty は、X11 で動かしたときだけ IBus 互換の D-Bus でつながる。`linux_display_server x11` と `GLFW_IM_MODULE=ibus` で動かす。
- Hermes のデスクトップアプリなど、Wayland で動かすと宣言した Electron のアプリは、代わりに X11 で動かし、XIM でつなぐ（`local.gui_ime_on_x11`）。

kitty と Electron は、2027-01-02 に `nixos-desktop` の Weston 16.0.0 の中で確かめた。Wayland ではローマ字のまま入り、X11 では変換できた。代償として、Windows の表示の拡大率によっては X11 の文字がぼやけることがある。
fcitx5 は X11 だけで動かす。Wayland モジュールは WSLg で接続が切れて fcitx5 ごと落ちるという報告が多く、ng の経路にも要らないため、`Behavior/DisabledAddons` で読み込まない。
Home Manager の `fcitx5-daemon` は `graphical-session.target` で起動するが WSL はこの target に到達しない（[microsoft/WSL#11945](https://github.com/microsoft/WSL/issues/11945)）。そこで同じユニットを `default.target` でも起動し、linger を有効にして、ターミナルを開く前から動かす。
起動直後は XWayland がまだ無いことがあるので、`:0` につながるまで待ってから起動する。XWayland が再起動すると fcitx5 は終了コード 0 で終わるので `Restart=always` にする。fcitx5 は画面の構成を起動時にしか読まないので、モニターの構成が変わったら `fcitx5-screen-watch` が fcitx5 を再起動する。
スタートメニューから起動したアプリは、シェルを経由しないので Home Manager の環境変数（`SDL_IM_MODULE` など）を受け取らない。kitty と Electron のアプリには、起動のラッパーで渡す。ng は kitty から起動する。

kitty と端末のフォントだけを入れる機能を新しく作る案も退け、既存の `gui` を使った。
代償として OBS、Chrome、LibreOffice、Zoom なども入り、ダウンロードと WSL のディスクが数 GB 単位で増える。どれも binary cache から取るので、会社 PC でのビルドは起きない。
描画は mesa のソフトウェア描画のままにし、遅いと感じたら `wsl.useWindowsDriver` で Windows の GPU ドライバーを使う。

## uv が取得する Python を nix-ld で動かす

会社の Python プロジェクトは uv で依存を固定し（`uv.lock`）、Python 3.8 から 3.14 までの互換性を確かめる。
uv が取得する Python（python-build-standalone）と PyPI の manylinux wheel は一般的な Linux 向けに動的リンクされていて、NixOS にはローダーの `/lib64/ld-linux-x86-64.so.2` がないので起動しない。
このホストでは `programs.nix-ld.enable` で nix-ld を入れ、どのシェルからでも動くようにする。

Nix の python3 で venv を作る案は退けた。nixpkgs 26.05 には Python 3.8 がなく、wheel のバイナリが `libstdc++.so.6` を見つけられない。
2026-10-14 に nixos-desktop で、Nix の Python 3.13 に入れた shapely 2.1.2 の import が `ImportError: libstdc++.so.6: cannot open shared object file` で失敗した。
nix-ld はこの場合を助けない。Nix の Python は `/nix/store` のローダーを使うので、nix-ld を経由しない。

uv が取得した Python だけを使わせるため、[programming.dsl](../../props/development/programming.dsl) は nix-ld と一緒に `programs.uv.settings.python-preference` を `only-managed` にする。
uv の既定の `managed` は、取得済みの Python がないと、ダウンロードより PATH 上の Python を優先する（uv の文書の「Python versions」）。PATH には [shell.dsl](../../props/development/shell.dsl) の Nix の python3 があるので、そのままでは上の venv ができる。
逆に `only-managed` は、nix-ld がないと起動できない Python しか選ばない。二つは一緒にしか意味がないので、規則 `use_uv` が両方をまとめて要求する。
環境変数の `UV_PYTHON_PREFERENCE` ではなく uv の設定ファイル（`~/.config/uv/uv.toml`）に書くのは、環境変数がログインシェルから起動したプロセスにしか設定されないから。

nix-ld の代償は、uv 以外のダウンロードしたビルド済みバイナリもホスト全体で動くようになり、Nix の管理外のものが入り込んでも起動の失敗で気づけなくなること。
Nix でビルドしたプログラムには影響しない。ローダーと RUNPATH が `/nix/store` を指していて `/lib64` を使わず、nix-ld はライブラリを `/usr/lib` ではなく `NIX_LD_LIBRARY_PATH` で自分にだけ渡す。
nix-ld 2.0.6 は、外部のバイナリのために設定した `LD_LIBRARY_PATH` をそのプログラムの実行が始まる前に戻すので、子プロセスにも伝わらない（`src/main.rs` の entry trampoline）。

退けた案と理由:

- buildFHSEnv の環境に入って作業する: 一般的なバイナリが動く範囲をその環境に閉じられるが、`.venv` の Python を使う処理（テスト、CLI、エディタの LSP）をすべて環境の中で起動する必要があり、入り忘れると失敗する。環境の中では `/etc` が置き換わり、`sudo` が失敗する
- プロジェクトに `shell.home.nix` や `flake.nix` を置く: リポジトリは Nix を使わない同僚と共有するので、自分しか保守できないファイルを残すことになる
- direnv で devShell に入る: direnv は環境変数を読み込むだけで、ローダーを用意できない

デスクトップでは nix-ld を有効にしない（[mimikopi-env.md](./mimikopi-env.md#buildfhsenv-で動かす)）。

## 見直す条件

- 会社 PC ではなく個人の PC で使うことになったら、制限を外し、age 鍵、秘密、tailnet を入れ直す
- 社用の Claude や Codex のアカウントがある会社に移ったら、`local_ai_agents` を選び、社用のアカウントでログインする。その前に、自分用のプラグインやフックを会社の作業で使ってよいかを、その会社の規程で確かめる
- `nixos-wsl` の input は、NixOS-WSL に `release-26.11` がまだ無いので `main` を使っている。`release-26.11` が出たら切り替える
- NixOS のリリースを上げるときは、`nixos-wsl` の input も対応する `release-YY.MM` に上げる
- WSLg の Weston が text-input-v3 を持ったら、kitty と Electron のアプリを Wayland に戻す
