{
  lib,
  pkgs,
  inputs,
}:
{
  nixos =
    { host }:
    let
      locale = host.locale or "ja_JP.UTF-8";
      isAdmin = account: account.admin or false;
    in
    {
      imports = [ ../../modules/nixos/systemd-ordering.nix ];
      home-manager.backupFileExtension = "bak";
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      networking.hostName = host.hostname;
      system.stateVersion = host.state_version;
      time.timeZone = host.timezone;
      i18n.defaultLocale = locale;
      i18n.extraLocaleSettings = lib.genAttrs (map (category: "LC_${category}") [
        "ADDRESS"
        "IDENTIFICATION"
        "MEASUREMENT"
        "MONETARY"
        "NAME"
        "NUMERIC"
        "PAPER"
        "TELEPHONE"
        "TIME"
      ]) (_: locale);
      users.users = builtins.listToAttrs (
        map (account: {
          inherit (account) name;
          value = {
            isNormalUser = true;
            description = account.description or account.name;
            extraGroups =
              (account.extra_groups or [ ]) ++ [ "networkmanager" ] ++ lib.optional (isAdmin account) "wheel";
            shell = pkgs.${account.shell or "bash"};
            initialPassword = account.initial_password or null;
            initialHashedPassword = account.initial_hashed_password or null;
            hashedPassword = account.hashed_password or null;
          };
        }) host.users
      );
      security.sudo.extraConfig = ''
        Defaults env_keep += "SSH_AUTH_SOCK"
      '';
      security.sudo.extraRules = map (account: {
        users = [ account.name ];
        commands = [
          {
            command = "/run/current-system/sw/bin/nixos-rebuild";
            options = [ "NOPASSWD" ];
          }
        ];
      }) (builtins.filter isAdmin host.users);
      nixpkgs.config.allowUnfree = true;
      nix.settings.experimental-features = [
        "nix-command"
        "flakes"
      ];
      # Nix のビルドや転送・GC は、ほかの作業に CPU とディスク I/O を譲る。
      nix.daemonCPUSchedPolicy = "idle";
      nix.daemonIOSchedClass = "idle";
      nix.gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 30d";
      };
      nix.settings.auto-optimise-store = true;
      environment.systemPackages = [
        inputs.home-manager.packages.${pkgs.stdenv.hostPlatform.system}.home-manager
      ];
    };
}
