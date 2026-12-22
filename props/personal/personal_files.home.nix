# 利用目的: 持ち主の個人のファイルと秘密を、このアカウントのホームに置く。git のコミットにも持ち主の名前を使う。
# 持ち主のアカウントは、LAN の鍵でほかのホストから ssh でログインできる。connect_ssh は、このアカウントを Host ブロックのログイン名にする。
{
  config,
  lib,
  ...
}:
let
  private_repos = import ./private_repos.nix { home = config.home.homeDirectory; };
  homePath =
    path:
    if (lib.hasPrefix "/" path) || (builtins.elem ".." (lib.splitString "/" path)) then
      throw "personal_files: destinations must live below the user's home"
    else
      "${config.home.homeDirectory}/${path}";
  # user は config から決まる引数なので、重複はモジュールの形ではなく値の側で確かめる。
  uniquePaths =
    message: items: if lib.allUnique (map (item: item.path) items) then items else throw message;
  repos = config.local.personalFiles.repos;
  files = uniquePaths "personal_files: duplicate secret destination" (
    map (item: {
      inherit (item) secret;
      path = homePath item.path;
      mode = item.mode or "600";
    }) ((config.local.owner.secrets or [ ]) ++ config.local.personalFiles.secrets)
  );
  keys = uniquePaths "personal_files: duplicate SSH key filename" (
    map (
      key:
      if builtins.match "[A-Za-z0-9_][A-Za-z0-9_.-]*" key.name == null then
        throw "personal_files: invalid SSH key filename"
      else
        {
          inherit (key) secret;
          path = "${config.home.homeDirectory}/.ssh/${key.name}";
          mode = "600";
          ssh_key = true;
        }
    ) (config.local.personalFiles.sshKeys)
  );
in
{
  options.local.personalFiles = {
    repos = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "このホームに clone する非公開リポジトリ ({ url; dest; })。";
    };
    secrets = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "持ち主の秘密に加えてこのホームに置く秘密の宛先 ({ secret; path; mode ?; })。";
    };
    sshKeys = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "SSH keys placed under ~/.ssh by personal_files ({ secret; name; }).";
    };
  };
  config = {
    local.private_repos.personal_files = map (repo: {
      inherit (repo) url;
      dest = homePath repo.dest;
    }) repos;
    # clone するリポジトリごとに、GitHub の鍵を置く。
    local.secrets.personal_files = map (_: private_repos.github_secret) repos ++ files ++ keys;
  };
}
