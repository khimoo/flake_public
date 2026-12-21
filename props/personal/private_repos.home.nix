{
  config,
  lib,
  pkgs,
  ...
}:
let
  checkout = import ../editor/checkout.nix { home = config.home.homeDirectory; };
  declared = lib.concatLists (builtins.attrValues config.local.private_repos);
  inHome = path: lib.hasPrefix "${config.home.homeDirectory}/" path && !builtins.elem ".." (lib.splitString "/" path);
  repos =
    if !builtins.all (repo: inHome repo.dest) declared then
      throw "private_repos: mutable checkouts must belong to this user's home directory"
    else if !lib.allUnique (map (repo: repo.dest) declared) then
      throw "private_repos: duplicate clone destination"
    else
      declared;
  key = "${config.home.homeDirectory}/.ssh/id_github";
  ssh = "${lib.getExe' pkgs.openssh "ssh"} -i ${key} -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new";
  clone = pkgs.writeShellApplication {
    name = "clone-repos";
    runtimeInputs = [
      pkgs.git
      pkgs.coreutils
    ];
    text = ''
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
        if ! GIT_SSH_COMMAND='${ssh}' git clone "$repo" "$clone_tmp/repo"; then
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

      if [ "$dry_run" = 0 ] && [ ! -f ${lib.escapeShellArg key} ]; then
        echo "clone-repos: ${key} がない。switch で secrets が配置されたか確認する" >&2
        exit 1
      fi

      status=0
      ${lib.concatMapStringsSep "\n" (
        repo: "clone ${lib.escapeShellArg repo.url} ${lib.escapeShellArg repo.dest} || status=1"
      ) repos}
      exit "$status"
    '';
  };
  pull = pkgs.writeShellApplication {
    name = "pull-repos";
    runtimeInputs = [
      pkgs.git
      pkgs.openssh
    ];
    text =
      lib.optionalString (repos != [ ]) ''
        export GIT_SSH_COMMAND='${ssh}'
      ''
      + ''
        status=0
        # 配列にしておくと、private repo がなく対象が flake 自身だけのときも shellcheck の SC2043 にならない。
        targets=(${lib.escapeShellArgs (lib.unique ([ checkout.root ] ++ map (repo: repo.dest) repos))})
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
  };
in
{
  # 機能ごとに clone する非公開リポジトリ。{ url; dest; } キーは足す機能の名前。
  options.local.private_repos = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.attrs);
    default = { };
  };
  config.home.packages = [ pull ] ++ lib.optional (repos != [ ]) clone;
}
