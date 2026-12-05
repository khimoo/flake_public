{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers) home inputs users;
  # デスクトップや WSL だけでなく、CLI の利用目的を選んでいないサーバでも同じ設定になる。
  hostUsers = lib.concatMap (host: lib.attrValues host.config.home-manager.users) (
    lib.attrValues inputs.self.nixosConfigurations
  );
  usesGitHubSsh =
    user:
    user.programs.git.enable
    && user.programs.git.settings.url."git@github.com:".pushInsteadOf == "https://github.com/"
    && user.programs.gh.enable
    && user.programs.gh.settings.git_protocol == "ssh"
    && !user.programs.gh.gitCredentialHelper.enable;
in
{
  git-contracts =
    (lib.lazyDerivation {
      derivation = (
        # git_identity を選んだユーザーにだけ、持ち主の名前が入る。
        assert users.alice.programs.git.settings.user.name == "Alice";
        assert !(users.bob.programs.git.settings ? user);
        assert builtins.all usesGitHubSsh hostUsers;
        assert usesGitHubSsh home.config;
        pkgs.runCommand "git-contracts" { } ''
          echo "git contracts passed" > "$out"
        ''
      );
    })
    // {
      elements = [
        "git"
        "git_identity"
        "github_git_protocol"
        "machine_base"
        "shell"
      ];
    };
}
