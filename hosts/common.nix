# 全 NixOS ホストが共有するもの: 起動順序の検査、持ち主の option、Home Manager の統合、
# この flake を読める Nix、overlay。ホストごとの値は hosts/<host>/default.nix に置く。
{
  inputs,
  ...
}:
{
  imports = [
    ../lib/systemd-ordering.nix
    ./owner-options.nix
    inputs.home-manager.nixosModules.home-manager
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nixpkgs.overlays = import ../overlays/all.nix { inherit inputs; };

  system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;

  home-manager = {
    backupFileExtension = "bak";
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit inputs; };
    # 持ち主の option は管理される全アカウントのホームまで届き、選ばれたホームモジュールが読む
    # （hosts/owner-options.nix が宣言し、default が hosts/owner.nix の値にする）。
    sharedModules = [ ./owner-options.nix ];
  };
}