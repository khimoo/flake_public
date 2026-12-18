{ lib, pkgs }:
let
  _quote =
    { value }:
    ("'" + builtins.replaceStrings [ "'" ] [ "'\"'\"'" ] value) + "'";
in
{
  public =
    { user }:
    {
      github_secret = {
        secret = "git_ssh_key";
        path = user.home + "/.ssh/id_github";
        mode = "600";
      };
    };
  home =
    {
      user,
      checkout,
      incoming,
    }:
    let
      repos = map (w: w.value) incoming;
      destinations = { };
      destinations'3 = builtins.foldl' (
        destinations': repo:
        if
          (!(lib.hasPrefix (user.home + "/") repo.dest))
          || (builtins.elem ".." (lib.splitString "/" repo.dest))
        then
          builtins.throw "private_repos: mutable checkouts must belong to this user's home directory"
        else if builtins.hasAttr repo.dest destinations' then
          builtins.throw "private_repos: duplicate clone destination"
        else
          destinations' // { ${repo.dest} = true; }
      ) destinations repos;
      key = user.home + "/.ssh/id_github";
      ssh = "${lib.getExe' pkgs.openssh "ssh"}${
        (" -i " + key) + " -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
      }";
      clone_head = ''
        dry_run=0
        if [ "''${1:-}" = "--dry-run" ]; then
          dry_run=1
        fi

        clone() {
          local repo=$1 dest=$2 parent clone_tmp
          if [ -e "$dest" ] || [ -L "$dest" ]; then
            if [ ! -e "$dest/.git" ]; then
              echo "clone-repos: $dest exists but is not a Git checkout; inspect it before retrying" >&2
              return 1
            fi
            return 0
          fi
          if [ "$dry_run" = 1 ]; then
            echo "clone-repos: (dry-run) $repo を $dest へ clone する予定" >&2
            return 0
          fi
          parent=$(dirname "$dest")
          if ! mkdir -p "$parent"; then
            return 1
          fi
          if ! clone_tmp=$(mktemp -d "$parent/.private-clone.XXXXXX"); then
            return 1
          fi
          if ! GIT_SSH_COMMAND=GIT_SSH_PLACEHOLDER git clone "$repo" "$clone_tmp/repo"; then
            rm -rf -- "$clone_tmp"
            return 1
          fi
          if [ -e "$dest" ] || [ -L "$dest" ]; then
            rm -rf -- "$clone_tmp"
            echo "clone-repos: $dest appeared during clone; refusing to overwrite" >&2
            return 1
          fi
          if ! mv "$clone_tmp/repo" "$dest"; then
            echo "clone-repos: failed to move checkout to $dest" >&2
            rm -rf -- "$clone_tmp"
            return 1
          fi
          rm -rf -- "$clone_tmp"
        }

        if [ "$dry_run" = 0 ] && [ ! -f KEY_QUOTED_PLACEHOLDER ]; then
          echo "clone-repos: KEY_PLACEHOLDER がない。switch で secrets が配置されたか確認する" >&2
          exit 1
        fi

        status=0
      '';
      clone_tail = "\nexit \"$status\"\n";
      clone_head' = builtins.replaceStrings [ "KEY_PLACEHOLDER" ] [ key ] (
        builtins.replaceStrings [ "KEY_QUOTED_PLACEHOLDER" ] [ (_quote { value = key; }) ] clone_head
      );
      t = lib.splitString "GIT_SSH_PLACEHOLDER" clone_head';
      before = builtins.elemAt t 0;
      after = builtins.elemAt t 1;
      calls = builtins.concatStringsSep "\n" (
        map (
          r: ((("clone " + _quote { value = r.url; }) + " ") + _quote { value = r.dest; }) + " || status=1"
        ) repos
      );
      clone = pkgs.writeShellApplication {
        name = "clone-repos";
        runtimeInputs = [
          pkgs.git
          pkgs.coreutils
        ];
        text = ("${before}'${ssh}'${after}${calls}${clone_tail}");
      };
      targets = [ checkout.root ];
      targets'4 = builtins.foldl' (
        targets': repo':
        if !(builtins.elem repo'.dest targets') then targets' ++ [ repo'.dest ] else targets'
      ) targets repos;
      pull_text =
        (
          ''
            status=0
            # 配列にしておくと、private repo がなく対象が flake 自身だけのときも shellcheck の SC2043 にならない。
            targets=(''
          + builtins.concatStringsSep " " (map (p: _quote { value = p; }) targets'4)
        )
        + ''
          )
          for dest in "''${targets[@]}"; do
            if [ ! -e "$dest/.git" ]; then
              echo "pull-repos: $dest は clone されていない (clone-repos で clone する)" >&2
              status=1
              continue
            fi
            echo "==> $dest"
            git -C "$dest" pull --ff-only || status=1
          done
          exit "$status"
        '';
      pull_text'' =
        if repos != [ ] then
          lib.concatStrings [
            "export GIT_SSH_COMMAND='"
            ssh
            ''
              '
            ''
            pull_text
          ]
        else
          pull_text;
      pull = pkgs.writeShellApplication {
        name = "pull-repos";
        runtimeInputs = [
          pkgs.git
          pkgs.openssh
        ];
        text = pull_text'';
      };
    in
    builtins.seq destinations'3 ({
      home.packages = [ pull ] ++ (if repos != [ ] then [ clone ] else [ ]);
    });
}
