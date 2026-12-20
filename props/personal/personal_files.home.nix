# 利用目的: 持ち主の個人のファイルと秘密を、このアカウントのホームに置く。git のコミットにも持ち主の名前を使う。
# 持ち主のアカウントは、LAN の鍵でほかのホストから ssh でログインできる。connect_ssh は、このアカウントを Host ブロックのログイン名にする。
{
  lib,
  host,
  owner,
  user,
  ...
}:
let
  private_repos = import ./private_repos.nix { inherit user; };
  homePath =
    path:
    if (lib.hasPrefix "/" path) || (builtins.elem ".." (lib.splitString "/" path)) then
      throw "personal_files: destinations must live below the user's home"
    else
      "${user.home}/${path}";
  # user は config から決まる引数なので、重複はモジュールの形ではなく値の側で確かめる。
  uniquePaths =
    message: items: if lib.allUnique (map (item: item.path) items) then items else throw message;
  repos = host.private_repos or [ ];
  files = uniquePaths "personal_files: duplicate secret destination" (
    map (item: {
      inherit (item) secret;
      path = homePath item.path;
      mode = item.mode or "600";
    }) ((owner.secrets or [ ]) ++ (host.secrets or [ ]))
  );
  keys = uniquePaths "personal_files: duplicate SSH key filename" (
    map (
      key:
      if builtins.match "[A-Za-z0-9_][A-Za-z0-9_.-]*" key.name == null then
        throw "personal_files: invalid SSH key filename"
      else
        {
          inherit (key) secret;
          path = "${user.home}/.ssh/${key.name}";
          mode = "600";
          ssh_key = true;
        }
    ) (user.ssh_keys or [ ])
  );
in
{
  local.private_repos.personal_files = map (repo: {
    inherit (repo) url;
    dest = homePath repo.dest;
  }) repos;
  # clone するリポジトリごとに、GitHub の鍵を置く。
  local.secrets.personal_files = map (_: private_repos.github_secret) repos ++ files ++ keys;
}
