node: repository:
{
  config,
  inputs,
  pkgs,
  ...
}:
{
  imports = [ inputs.reading.homeModules.default ];
  systemd.user.services.reading.Unit.OnFailure = (import ../system/failure_notify.nix { }).on_failure;
  home.packages = [
    inputs.book-map.packages.${pkgs.stdenv.hostPlatform.system}.default
    (pkgs.callPackage ./dpt-rp1-py { })
  ];
  programs.reading = {
    enable = true;
    quaderno = true;
    inherit node;
    backup = {
      inherit repository;
      passwordFile = "${config.home.homeDirectory}/.config/reading/backup.key";
    };
  };
}
