{ config, lib, pkgs, ... }:
let
  memex = config.services.memex;
  names = [ "Reading" ".Reading-share" ];
  prepare = pkgs.writeShellApplication {
    name = "prepare-reading-in-memex";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      vault=${lib.escapeShellArg memex.vaultDir}
      ${lib.getExe memex.package} apply-excludes
      # Reading の CLI は引数なしならホーム直下を参照する。
      for name in ${lib.escapeShellArgs names}; do
        link="$HOME/$name"
        if [[ -L $link && $(realpath -m -- "$link") == "$vault/$name" ]]; then
          continue
        fi
        ln -sT -- "$vault/$name" "$link"
      done
    '';
  };
in
{
  programs.reading.root = "${memex.vaultDir}/Reading";
  services.memex.excludePaths = names;
  home.sessionVariables.BOOK_MAP_ROOT = config.programs.reading.root;
  systemd.user.services.reading = {
    Unit.ConditionPathIsDirectory = "${memex.vaultDir}/.git";
    Service.ExecStartPre = lib.getExe prepare;
  };
}
