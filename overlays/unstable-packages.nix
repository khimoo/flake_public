# 安定チャンネル (nixos-26.11) の版に実害のある既知バグがあり、nixos-unstable で修正済みのパッケージだけを差し替える。
# 採用基準と外す条件は docs/architecture/unstable-packages.md を参照。
inputs: _final: prev:
let
  # legacyPackages には nixpkgs.config (allowUnfree 等) が乗らないため、安定側の config を引き継いで読む。
  unstable = import inputs.nixpkgs-unstable {
    inherit (prev.stdenv.hostPlatform) system;
    inherit (prev) config;
  };
in
{
  inherit (unstable)
    xdg-desktop-portal-cosmic
    ;
}
