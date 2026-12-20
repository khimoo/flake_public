# lib/configurations.nix が backupFileExtension を設定しているので、Home Manager は管理外のものを .bak に退避して上書きする。
# targets に挙げた場所だけは、利用者や Claude・Codex が作ったものや手で張ったリンクを動かさないよう、その前に switch を止める。
# 置き換えてよいのは、旧世代（初回は無い）か、activation を再試行している新世代の home-files で同じ target を指すリンクだけ。
# Home Manager はリンクを "$(readlink -e "$newGenPath/home-files")/<target>" として張る（files.nix の linkGeneration）。
{ config, lib, ... }:
let
  inherit (config.homeFileGuard) targets;
  # targets の祖先（ホームの直下まで）。どれかがリンクだと、Home Manager はリンク先に書いてしまう。
  ancestors = lib.unique (
    lib.concatMap (
      target:
      let
        parts = lib.splitString "/" target;
      in
      map (n: lib.concatStringsSep "/" (lib.take n parts)) (lib.range 1 (builtins.length parts - 1))
    ) targets
  );
in
{
  options.homeFileGuard.targets = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Home Manager が既存のものを .bak に退避せず、switch を止める home.file の target（ホームからの相対パス）。";
  };
  config.home.activation.homeFileGuard = lib.mkIf (targets != [ ]) (
    lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
      guardOldFiles=""
      if [[ -v oldGenPath ]]; then
        guardOldFiles=$(readlink -e "$oldGenPath/home-files" || true)
      fi
      guardNewFiles=$(readlink -e "$newGenPath/home-files" || true)
      guardTaken=0
      for dir in ${lib.escapeShellArgs ancestors}; do
        if [ -L "$HOME/$dir" ]; then
          echo "home-file-guard: $HOME/$dir がリンクなので、その下に張らない。実体のディレクトリにしてから switch し直す" >&2
          guardTaken=1
        fi
      done
      for target in ${lib.escapeShellArgs targets}; do
        guardPath="$HOME/$target"
        if [ -L "$guardPath" ]; then
          guardLink=$(readlink "$guardPath")
          if [ -n "$guardOldFiles" ] && [ "$guardLink" = "$guardOldFiles/$target" ]; then continue; fi
          if [ -n "$guardNewFiles" ] && [ "$guardLink" = "$guardNewFiles/$target" ]; then continue; fi
        elif [ ! -e "$guardPath" ]; then
          continue
        fi
        echo "home-file-guard: $guardPath がすでにあるので置き換えない。名前を変えるか退避してから switch し直す" >&2
        guardTaken=1
      done
      [ "$guardTaken" = 0 ]
    ''
  );
}
