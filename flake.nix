{
  description = "NixOS configuration";
  inputs = {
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
    # ここで revision を固定して zen_browser.star がプロファイルに置く（docs/howtouse/browsers.md）。
    zen-pane-manager = {
      url = "github:001vamp/zen-pane-manager";
      flake = false;
    };
    # RustOwl公式のインストール案内で紹介されているNix community flake。
    # 上流のnixpkgs/toolchain固定をそのまま使い、専用sysrootをstoreに閉じる。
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
    # T3 Code 上で動かす pstack（poteto の作業手順スキル集）の移植版。revision を固定し、
    # config/elements/t3code.star が ~/.local/share/pstack-t3 にリンクする。
    pstack-t3 = {
      url = "github:creedants/pstack-t3";
      flake = false;
    };
    # memex(Obsidian vault)同期の mechanism(vault のバイナリを git-annex で Drive に置く同期 + secret 暗号文の
    # 実行時復号)。flake_public は modules/home-manager/memex.nix で clone 位置だけ注入する。
    # mechanism は public repo に切り出したので github:(https 取得)で引く。ノート本文は別の
    # private repo。git+ssh をやめたことで、この flake の eval に SSH 鍵が要らなくなる。
    memex-nix = {
      url = "github:khimoo/memex-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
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
      url = "github:InukaAsith/TwinDesk/v3.2.1";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # GitHub に公開するまでは手元の checkout のコミット済みの内容を読む。このホストの外では取得できない。
    # 公開後は url を "github:khimoo/qml-overlay-compositor" に替えて `nix flake update qml-overlay-compositor` する。
    # nixpkgs を揃えるのは、オーバーレイの中で起動する Quickshell に本体の Qt のプラグインのパスが引き継がれるため。
    qml-overlay-compositor = {
      url = "git+file:///home/pomu/sagyo/qml-overlay-compositor";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # オーバーレイと同じ Qt を使い、手元の checkout のコミットを固定する。
    qml-media-pinboard = {
      url = "git+file:///home/pomu/sagyo/qml-media-pinboard";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      configurations = import ./lib/configurations.nix { inherit inputs; };
      inherit (configurations) overlays;
    in
    {
      packages.x86_64-linux = {
        inherit (inputs.rustowl.packages.x86_64-linux) rustowl rustowl-nvim;
        twindesk = nixpkgs.legacyPackages.x86_64-linux.callPackage ./packages/twindesk {
          twindesk = inputs.twindesk.packages.x86_64-linux.twindesk;
        };
      };

      nixosConfigurations = configurations.nixosHosts;

      # Mac のホストのファイル（config/hosts/pomu-macos.toml）は、会社のインターンで使い始めるまで置かない。
      # confgen を aarch64-darwin で build するため、置くと Linux の check.sh からはこの構成を評価できなくなる
      # （docs/architecture/confgen.md）。
      homeConfigurations = configurations.homeHosts;

      checks = import ./tests { inherit inputs configurations; };

      devShells.x86_64-linux = import ./devShells {
        pkgs = import nixpkgs {
          system = "x86_64-linux";
          inherit overlays;
          config.allowUnfree = true;
        };
      };
    };
}
