# 利用目的: 持ち主の個人のファイルと秘密を、このアカウントのホームに置く。git のコミットにも持ち主の名前を使う。
# 持ち主のアカウントは、LAN の鍵でほかのホストから ssh でログインできる。connect_ssh は、このアカウントを Host ブロックのログイン名にする。
{ lib }:
let
  _home_path =
    { user, path }:
    if (lib.hasPrefix "/" path) || (builtins.elem ".." (lib.splitString "/" path)) then
      builtins.throw "personal_files: destinations must live below the user's home"
    else
      (user.home + "/") + path;
in
{
  role = true;
  writes =
    {
      user,
      host,
      owner,
      private_repos,
      secrets,
    }:
    let
      result = [ ];
      result'4 = builtins.foldl' (
        result': repo:
        let
          result'' = result' ++ [
            {
              target = "private_repos";
              value = {
                url = repo.url;
                dest = _home_path {
                  user = user;
                  path = repo.dest;
                };
              };
            }
          ];
        in
        result''
        ++ [
          {
            target = "secrets";
            value = private_repos.github_secret;
          }
        ]
      ) result ((host.private_repos or [ ]));
      destinations = { };
      loop =
        builtins.foldl'
          (
            acc': item:
            let
              destinations' = acc'.destinations;
              result'5 = acc'.result;
            in
            let
              path = _home_path {
                user = user;
                path = item.path;
              };
            in
            if builtins.hasAttr path destinations' then
              builtins.throw "personal_files: duplicate secret destination"
            else
              let
                destinations'' = destinations' // {
                  ${path} = true;
                };
                result'6 = result'5 ++ [
                  {
                    target = "secrets";
                    value = {
                      secret = item.secret;
                      path = path;
                      mode = item.mode or "600";
                    };
                  }
                ];
              in
              {
                destinations = destinations'';
                result = result'6;
              }
          )
          ({
            destinations = destinations;
            result = result'4;
          })
          ((owner.secrets or [ ]) ++ (host.secrets or [ ]));
      destinations'3 = loop.destinations;
      result'7 = loop.result;
      names = { };
      loop' =
        builtins.foldl'
          (
            acc'': key:
            let
              names' = acc''.names;
              result'8 = acc''.result;
            in
            let
              name = key.name;
            in
            if builtins.match "[A-Za-z0-9_][A-Za-z0-9_.-]*" name == null then
              builtins.throw "personal_files: invalid SSH key filename"
            else if builtins.hasAttr name names' then
              builtins.throw "personal_files: duplicate SSH key filename"
            else
              let
                names'' = names' // {
                  ${name} = true;
                };
                result'9 = result'8 ++ [
                  {
                    target = "secrets";
                    value = {
                      secret = key.secret;
                      path = (user.home + "/.ssh/") + name;
                      mode = "600";
                      ssh_key = true;
                    };
                  }
                ];
              in
              {
                names = names'';
                result = result'9;
              }
          )
          ({
            names = names;
            result = result'7;
          })
          ((user.ssh_keys or [ ]));
      names'3 = loop'.names;
      result'10 = loop'.result;
    in
    builtins.seq loop (builtins.seq loop' (result'10));
}
