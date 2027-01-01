# 会社 PC の NixOS-WSL（nixos-work-wsl）

会社の Windows PC 上で動かす NixOS-WSL は、本 flake の `nixosConfigurations.nixos-work-wsl` で管理します。
個人の機密情報や自宅マシンへの接続経路を持たせない構成です。

設計: [会社 PC の NixOS-WSL の設計](../architecture/wsl.md)

## 新しい PC へのセットアップ

1. Windows に NixOS-WSL のイメージをインストールして起動します。イメージは flake の nixpkgs と同じリリース（26.11 なら 2611.x）のものを使用してください。起動すると既定のユーザー `nixos` でログインした状態になります。
2. GitHub 上の flake を直接指定して switch を実行します。この時点では git は未導入ですが、リポジトリの clone も `nix.conf` の事前設定も不要です。

   ```sh
   sudo nixos-rebuild switch --flake github:khimoo/flake_public#nixos-work-wsl
   ```

3. Windows の PowerShell から WSL を再起動します。これによりホスト名が `nixos-work-wsl` に切り替わります。

   ```powershell
   wsl --terminate NixOS
   ```

4. flake を HTTPS 経由で clone します（※この PC からは push しないでください）。

   ```sh
   git clone https://github.com/khimoo/flake_public.git ~/sagyo/flake_public
   ```

## 更新手順

```sh
git -C ~/sagyo/flake_public pull
sudo nixos-rebuild switch
```

手順 2 の switch により `/etc/nixos` が `~/sagyo/flake_public` へのシンボリックリンクになっているため、`--flake` を指定しなくてもホスト名と一致する構成が自動で適用されます（[configuration.md](../architecture/configuration.md#etcnixos-のリンク) 参照）。
手順 4 の clone を行う前はリンク先が存在しないため、`--flake` を省略すると失敗します。clone が完了するまでは手順 2 と同様に flake を明示して switch を実行してください。
flake の設定変更は自宅マシン側で行って push し、この PC では pull のみを行います。

## 会社の Git と SSH 設定

会社用の Git ユーザー名とメールアドレスは `~/.gitconfig` に直接記述し、本リポジトリ内には記述しないでください。
`~/.gitconfig` が存在しない状態で `git config --global` を実行すると、Home Manager が管理する読み取り専用の `~/.config/git/config` に書き込もうとして失敗します。そのため、初回は `--file` オプションでファイルを明示して設定してください。

```sh
git config --file ~/.gitconfig user.name "<会社での名前>"
git config --file ~/.gitconfig user.email "<会社のメールアドレス>"
```

会社の GitHub 用 SSH 鍵の設定（`Host` や `IdentityFile`）は、`~/.ssh/config` に手動で記述します。鍵ファイル自体は `~/.ssh/` に配置してください。このホストでは Home Manager による `~/.ssh/config` の管理を行わないため、会社の規定手順に従って柔軟に設定できます。

## uv による開発

会社の Python プロジェクトは、uv が取得する Python と PyPI の manylinux wheel で動かします。ユーザーの利用目的 `programming_without_ai` が右辺に挙げる `use_uv` が、uv と nix-ld をまとめて入れるため、任意のシェルから `uv sync` や `uv run` を実行でき、`.venv` 内の Python もそのまま起動します（[設計](../architecture/wsl.md#uv-が取得する-python-を-nix-ld-で動かす)）。
uv は Home Manager が生成する `~/.config/uv/uv.toml` の設定に従い、uv が取得・管理する Python のみを使用します。

wheel のインポート時に `cannot open shared object file` が発生した場合は、該当ライブラリを含むパッケージを [props/system/base.dsl](../../props/system/base.dsl) の `nix_ld(m)` の右辺に `pkgs.<パッケージ> in nixos.programs.nix-ld.libraries(m)` と追記して switch してください。指定したパッケージは、zlib や libstdc++ などの既定ライブラリ群に追加されます。

Neovim の pyright にプロジェクト固有の `.venv` を認識させるには、`source .venv/bin/activate` を実行してから nvim を起動してください。pyright はプロジェクト内の `.venv` を自動検索せず、PATH 上の `python` を参照します。activate しないと Nix 提供の python3 が使われてしまい、依存パッケージや uv workspace 内の別パッケージの import が `could not be resolved` エラーになります。

## ローカルのモデルを動かす

この PC の NVIDIA の GPU で Qwen4-35B-A3B を動かし、OpenAI / Anthropic 互換の API を `http://127.0.0.1:8080/v1` に出します（[設計](../architecture/wsl.md#ローカルのモデルを-windows-の-nvidia-ドライバで動かす)）。自宅のデスクトップと同じ [PolyStrata](./local-llm.md) を使います。

手順 1〜3 を終えるまで、この規則を選んだ構成を switch しないでください。switch すると、モデルのダウンロードが始まります。

1. WSL のディスクを、空きのある SSD に移します。モデルは約 35 GiB、残しておく会話の状態は最大 8 GiB です。C: が一杯になると、WSL は何も書けなくなります。PowerShell で、退避してから移します。退避先と移動先には、C: ではないドライブのフォルダを書きます。

   ```powershell
   wsl --shutdown
   wsl --export NixOS <退避先のフォルダ>\nixos.tar
   wsl --manage NixOS --move <移動先のフォルダ>
   ```

   `--move` が使えないときは、`wsl --update` で WSL を更新します。WSL が起動し、ファイルが残っていることを確かめたら、`nixos.tar` を消します。

2. WSL に RAM を 20 GB 割り当てます。VRAM に載らない重み（最大で約 12 GB）を RAM に置くためです。既定は Windows の RAM の半分です。`%UserProfile%\.wslconfig` に書き、PowerShell で `wsl --shutdown` を実行すると、次の起動から効きます。

   ```ini
   [wsl2]
   memory=20GB
   ```

3. Windows の NVIDIA ドライバを確かめます。WSL の中で実行し、`CUDA Version` が 13.0 以上なら使えます。低いときは、Windows のドライバを更新します。

   ```sh
   LD_LIBRARY_PATH=/usr/lib/wsl/lib /usr/lib/wsl/lib/nvidia-smi
   ```

4. 自宅マシンで、[hosts/purposes.dsl](../../hosts/purposes.dsl) の nixos-work-wsl の選択に足して push します。この PC で、[更新手順](#更新手順)の pull と switch をします。

   ```text
   local_llm_wsl(nixos-work-wsl)
   ```

   最初の switch は、`polystrata` の起動に失敗したと表示することがあります。ダウンロードが起動の制限時間（90 秒）を超えるためで、サービスは自動で起動し直し、続きから取ります。

5. ダウンロードが終わるまで待ちます。端末をすべて閉じると、WSL はサービスごと止まるので、1 つ開いておきます。

   ```sh
   sudo ls -lh /var/lib/polystrata/models   # 15G と 21G の 2 つが揃うまで増える
   journalctl -u polystrata -f              # 終わると ready: http://127.0.0.1:8080/v1 が出る
   ```

   答えが返ることを確かめます。最初の要求でモデルを読み込むので、1 回目は時間がかかります。

   ```sh
   curl -s http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' -d '{
     "model": "qwen4-35b-a3b-gsq-rco-iq3_xxs",
     "messages": [{"role": "user", "content": "17×23 は？"}]
   }' | jq -r '.choices[0].message.content'
   ```

   答えが返らないときは、`sudo tail -n 50 /var/lib/polystrata/strata-qwen4-gsq.log` でエンジンのエラーを読みます。VRAM が足りないときは、GPU を使う Windows のアプリを閉じて、もう一度要求を送ります。

Windows のアプリのために GPU を空けるときは、[モデルを手で降ろします](./local-llm.md#モデルを手で降ろす)。

やめるときは、このモデルを使う [Hermes の選択と値](#hermes-を使う)、手順 4 の選択を一緒に消して switch し、`sudo rm -rf /var/lib/polystrata` でモデルを消します。

## ローカルのモデルで AI エージェントを使う

先に[ローカルのモデルを動かし](#ローカルのモデルを動かす)、WSL の中から `curl http://127.0.0.1:8080/v1/models` で一覧が返ることを確かめておきます。

### Hermes を使う

`hermes` コマンド、デスクトップアプリ、常駐する Gateway が入っています（[使い方](./cli-tools/hermes-agent.md)）。
モデルが手元にあっても、Web 検索は検索語と開く URL を外部のサービス（Tavily など）へ送ります。モデルが自分の判断で検索することもあるので、外に出せない情報を会話に書くときは気を付けてください。

既定のモデルは [hosts/nixos-work-wsl/default.nix](../../hosts/nixos-work-wsl/default.nix) の `local.hermes.defaultProvider` で Qwen4 に決めてあるので、選ばずに使えます。

```sh
hermes -z "17×23 は？"                  # 答えが返ることを確かめる
systemctl --user status hermes-agent    # Gateway が動いていることを確かめる
```

やめるときは、[hosts/purposes.dsl](../../hosts/purposes.dsl) の `local_hermes` と `hermes_desktop`、[hosts/nixos-work-wsl/default.nix](../../hosts/nixos-work-wsl/default.nix) の `local.hermes` を一緒に消します。値だけを残すと、宣言のない option になって評価が止まります。`~/.hermes` は残るので、手で消してください。

### ほかのエージェントも足す

Tailscale も age 鍵も置かずに、T3 Code、Claude Code、Codex と、設定リポジトリ（agents-private）の追従も入れられます。
設定リポジトリの中身は会社から読めるようになります。先に[設計](../architecture/wsl.md#ローカルのモデルで-ai-エージェントを使うとき)を読んで、置いてよいかを決めてください。

1. 自宅マシンで、[hosts/purposes.dsl](../../hosts/purposes.dsl) の nixos-work-wsl の選択に足します。`programming_without_ai` は残します。`translate_local` は、返信を日本語に書き直すときだけ選びます。

   ```text
   local_ai_agents(nixos-work-wsl, nixos)
   translate_local(nixos-work-wsl, nixos)
   ```

2. [hosts/nixos-work-wsl/default.nix](../../hosts/nixos-work-wsl/default.nix) に、T3 Code と書き直しで使うモデルのサーバーを書きます。

   ```nix
   home-manager.users.nixos.local.llm = {
     # T3 Code から使う Pi と OpenCode のモデル
     providers.local = {
       name = "Local model";
       baseUrl = "http://127.0.0.1:8080/v1";
       models."qwen4-35b-a3b-gsq-rco-iq3_xxs" = {
         name = "Qwen4-35B-A3B GSQ-RCO IQ3_XXS";
         contextWindow = 65536;
       };
     };
     # translate_local を選んだときだけ書く
     rewriter = {
       url = "http://127.0.0.1:8080/v1";
       model = "qwen4-35b-a3b-gsq-rco-iq3_xxs";
     };
   };
   ```

   `contextWindow` は、サーバーが実際に受け付ける長さに合わせます。

3. push し、この PC で [deploy key を作って設定リポジトリを clone](./agent-config.md#持ち主の-github-の鍵を置かないホストへの導入) してから、[更新手順](#更新手順)で switch します。

4. この PC で確かめます。

   ```sh
   systemctl --user status t3code hermes-agent
   systemctl --user start follow-agent-config
   pi --list-models
   ssh -G github-agents-private | grep identityfile
   ```

   `pi` は `local` のモデルを表示します。最後のコマンドは `~/.ssh/id_agents_private` だけを表示します。会社の鍵も出たときは、`~/.ssh/config` の `Host *` に書いた `IdentityFile` を `Host github.com` に移してください。

5. T3 Code は、[画面で Pi を有効にする手順](./t3code.md#pi-でローカルモデルを使う)に従います。

6. Hermes から T3 Code に作業を渡す場合は、T3 の画面で Pi のスレッドを開き、`$setup-pstack` で役を Pi に割り当てます。割り当ては、この PC の `~/.config/pstack-t3/roles.json` にだけ書かれます。

   この PC の Hermes には、自宅のホストを選ぶ `device="desktop"` がありません。Hermes は `PATH` にある `t3-pstack-run` をこの PC で実行し、`roles.json` に書かれた Pi のモデルを使います。割り当てる前に試すときは、モデルを指定します。

   ```sh
   t3-pstack-run --provider pi --model "local/qwen4-35b-a3b-gsq-rco-iq3_xxs" <リポジトリ> "<作業>"
   ```

`translate_local` は、Claude Code の返信と、Hermes の返信のうち ID に `qwen` を含むモデルのものを書き直します。

やめるときは、手順 1 の選択と手順 2 の値を一緒に消します。値だけを残すと、宣言のない option になって評価が止まります。`~/.pi`、`~/.t3` と clone した設定リポジトリは残るので、手で消してください。

## kitty と GUI アプリ

kitty などの GUI アプリケーションは WSLg を通じて Windows デスクトップ上にシームレスに表示され、Windows のスタートメニューにも登録されます。kitty はスタートメニューにピン留めしておくと便利です。
kitty の設定やキーバインドは自宅マシンと共通です（[cli-tools/kitty.md](./cli-tools/kitty.md) 参照）。

kitty（シェルや `hermes`）、Hermes のデスクトップアプリ、ng（GUI の Neovim）では、WSL の中で動く fcitx5 と Meltype で日本語を入力します。Windows 側の IME は、WSL のアプリには効きません。日本語と英数の切り替えは 半角/全角 か、Alt を押したまま ` を押します。日本語が打てなくなったら `systemctl --user restart fcitx5-daemon` を実行してください。kitty の中の Neovim では、skkeleton も使えます。

kitty と Hermes のデスクトップアプリは、日本語を打つために X11 で動きます（[設計](../architecture/wsl.md#gui-アプリを-wslg-で表示する)）。Windows の表示の拡大率によっては、文字がぼやけることがあります。日本語を打たない kitty を Wayland で開くときは、`kitty -o linux_display_server=wayland` を実行します。

ng は、`ng .` や `$EDITOR`（`ng-edit`、[neovim/ng.md](./neovim/ng.md#ほかのプログラムからエディタとして開く)）は kitty から起動してください。スタートメニューから起動した ng には日本語入力の設定が渡りません。

## この PC に配置してはならないもの

- age 秘密鍵（`~/.config/sops/age/keys.txt`）: 同一の鍵で自宅マシンログイン用の `lan_ssh_key` や GitHub 用の `git_ssh_key` まで復号できてしまうため。
- 個人アカウントでの Claude や Codex へのログイン: 会社のソースコードや業務情報が、会社契約のない外部サービスへ個人として送信されてしまうリスクがあるほか、認証情報（`~/.claude/.credentials.json`、`~/.codex/auth.json`）が社内から参照可能なディスク上に残ってしまうため。`claude` のコマンドは Hermes と一緒に入り、[local_ai_agents](#ほかのエージェントも足す) を選ぶと `codex` も入りますが、社用アカウントが支給されるまではログインしないでください。
- `khimoo` の push 権限を持つ認証情報: WSL の仮想ディスクは、会社の端末管理ツールや管理者から閲覧可能な状態にあるため。

利用目的を足した結果、秘密の復号、持ち主の Git identity や SSH 鍵、非公開リポジトリの自動の clone、sshd、Tailscale、リモートビルド、自宅のモデルのどれかが入ると、`nixos-work-wsl:` で始まるエラーが出て評価が止まります（[止めるものの一覧](../architecture/wsl.md#持ち込んではならないものは評価で止める)）。エラーに出た利用目的を選択から外してください。
手で置いた鍵や、CLI でのログインは止まりません。上の一覧に当たるものを置かないよう、自分で確かめてください。
正当な理由があって制限を解除する場合（私用 PC として利用することになった場合など）は、あらかじめ[設計の見直す条件](../architecture/wsl.md#見直す条件)を確認してください。
