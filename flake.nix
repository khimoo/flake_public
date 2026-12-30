{
  description = "NixOS configuration";
  inputs = {
    purposes = {
      url = "github:khimoo/purposes";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # twindesk が follows する。この flake のパッケージをここから取る基準は docs/architecture/unstable-packages.md を参照。
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake/beta";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    # Zen の Sine mod「Pane」。Sine のストアに無く、zen-browser-flake の sine.mods では入らないので、
    # ここで revision を固定して zen_browser.nix がプロファイルに置く（docs/howtouse/browsers.md）。
    zen-pane-manager = {
      url = "github:001vamp/zen-pane-manager";
      flake = false;
    };
    # RustOwl公式のインストール案内で紹介されているNix community flake。
    # 上流のnixpkgs/toolchain固定をそのまま使い、専用sysrootをstoreに閉じる。
    xsaved = {
      url = "github:khimoo/xsaved";
      flake = false;
    };
    rustowl.url = "github:nix-community/rustowl-flake";
    skk-jisyo = {
      url = "https://skk-dev.github.io/dict/SKK-JISYO.L.gz";
      flake = false;
    };
    musnix.url = "github:musnix/musnix"; # https://github.com/musnix/musnix
    nixvirt = {
      url = "https://flakehub.com/f/AshleyYakeley/NixVirt/0.6.0.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    claude-history = {
      url = "github:raine/claude-history";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents.url = "github:numtide/llm-agents.nix";
    # Hermes Agent 本体だけは upstream の main から取る（llm-agents.nix のリリース追従より先に
    # 新モデル対応を入れるため）。overlays/llm-agents.nix で hermes-agent を差し替える。
    hermes-agent.url = "github:NousResearch/hermes-agent";
    pstack-t3 = {
      url = "github:creedants/pstack-t3";
      flake = false;
    };
    # 設定 repo のスキルと output style が使う上流（overlays/agent-upstreams.nix）。
    awesome-claude-output-styles = {
      url = "github:smixs/awesome-claude-output-styles";
      flake = false;
    };
    fxtwitter-skill = {
      url = "github:mokouliszt/fxtwitter-skill";
      flake = false;
    };
    meta-harness = {
      url = "github:SaehwanPark/meta-harness";
      flake = false;
    };
    tsuzuri = {
      url = "github:MaryCache/tsuzuri";
      flake = false;
    };
    yomiyasu = {
      url = "github:nanaism/yomiyasu";
      flake = false;
    };
    # Vault の本文は別の非公開リポジトリに置き、評価時には取得しない。
    memex-nix = {
      url = "github:khimoo/memex-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    library-sync.url = "github:khimoo/library-sync";
    quaderno-sync.url = "github:khimoo/quaderno-sync";
    book-map.url = "github:khimoo/book-map";
    # comma と command-not-found が引く nix-index のデータベース。週次で生成済みのものを
    # 取り、手元で nixpkgs 全体を索引しない。判断は docs/howtouse/cli-tools/comma.md に置いた。
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # WSL ホストの OS 側（wsl.conf、既定ユーザー、ブートローダーの代わり）。nixpkgs に対応する
    # release-26.11 が上流にまだ無いので main を使う。release-26.11 が出たら切り替える（docs/architecture/wsl.md）。
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rnote.url = "github:khimoo/rnote";
    twindesk = {
      url = "github:InukaAsith/TwinDesk/v3.3.5";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Super 単押しのリリースバインドとオーバーレイを持つ Niri（docs/architecture/niri.md）。
    niri = {
      url = "github:khimoo/niri/overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    qml-media-pinboard = {
      url = "github:khimoo/qml-media-pinboard";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    piano-rhythm = {
      url = "github:khimoo/piano-rhythm";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      overlays = import ./overlays { inherit inputs; };
      # 全ホストが同じ源からコンパイルする: props/ の規則、hosts/ の選択と機械の事実、
      # props/ の外にあるリポジトリのアセット（projects/、暗号化済みファイル、CI スクリプト）。
      sources = [
        ./props
        ./hosts/purposes.dsl
        ./hosts/facts.dsl
        ./projects
        ./secrets
        ./scripts/ci/flake-deploy.py
        ./scripts/ci/gcs-object.py
      ];
      plan = inputs.purposes.lib.compile { from = sources; };
    in
    {
      packages.x86_64-linux = {
        inherit (inputs.rustowl.packages.x86_64-linux) rustowl rustowl-nvim;
        inherit (inputs.twindesk.packages.x86_64-linux) twindesk;
      };

      nixosConfigurations = import ./hosts/configurations.nix { inherit inputs plan; };

      checks = import ./tests { inherit inputs; };

      devShells.x86_64-linux = import ./devShells {
        pkgs = import nixpkgs {
          system = "x86_64-linux";
          inherit overlays;
          config.allowUnfree = true;
        };
      };
    };
}
