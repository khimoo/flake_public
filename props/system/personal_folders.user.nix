# ユーザーのホームの個人フォルダを、データ用ディスクに載せる。
# btrfs の subvol= は subvol の根しか指せないので、subvol をホームへ直接マウントする形では、ユーザーを足すたびに
# subvol を手で作ることになる。
name:
{ config, lib, ... }:
let
  home = config.users.users.${name}.home;
  root = "/mnt/personal";
  # データ用ディスクの上の名前と、ホームの中のフォルダ。
  folders = [
    {
      name = "downloads";
      directory = "ダウンロード";
    }
    {
      name = "videos";
      directory = "ビデオ";
    }
    {
      name = "music";
      directory = "音楽";
    }
    {
      name = "pictures";
      directory = "画像";
    }
    {
      name = "documents";
      directory = "ドキュメント";
    }
    {
      name = "games";
      directory = "Games";
    }
  ];
  base = "${root}/${name}";
  service = "personal-folders-${name}";
in
{
  # bind mount の元のディレクトリがないとマウントが失敗し、起動が緊急モードで止まる。tmpfiles は
  # local-fs.target の後に実行されて間に合わないので、マウントの前にこのサービスで作る。
  # 既にあるディレクトリの所有者とパーミッションは変えない。
  systemd.services.${service} = {
    description = "Create the personal folders of ${name} on the data disk";
    unitConfig = {
      DefaultDependencies = false;
      RequiresMountsFor = root;
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script =
      "[ -e \"${base}\" ] || install -d -m 0700 -o ${name} -g users \"${base}\"\n"
      + lib.concatMapStrings (
        folder:
        "[ -e \"${base}/${folder.name}\" ] || install -d -m 0755 -o ${name} -g users \"${base}/${folder.name}\"\n"
      ) folders;
  };
  fileSystems = builtins.listToAttrs (
    map (folder: {
      name = "${home}/${folder.directory}";
      value = {
        device = "${base}/${folder.name}";
        fsType = "none";
        options = [
          "bind"
          "x-systemd.requires=${service}.service"
          # GLib は bind mount をシステム内部とみなし、この指定がないとゴミ箱への移動を拒む。
          # remount では反映されないので、変えたら再起動する。
          "x-gvfs-trash"
        ];
      };
    }) folders
  );
}
