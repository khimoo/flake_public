# ユーザーのホームの個人フォルダを、データ用ディスクに載せる。
# btrfs の subvol= は subvol の根しか指せないので、subvol をホームへ直接マウントする形では、ユーザーを足すたびに
# subvol を手で作ることになる。
{ lib }:
let
  subvolume = "@personal";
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
in
{
  needs = [ "has_data_disk" ];
  nixos =
    { host }:
    {
      fileSystems.${root} = {
        device = host.data_device;
        fsType = "btrfs";
        options = [
          "subvol=${subvolume}"
          "noatime"
          "compress=zstd"
        ];
      };
    };
  user_nixos =
    { user }:
    let
      base = "${root}/${user.name}";
      service = "personal-folders-${user.name}";
    in
    {
      # bind mount の元のディレクトリがないとマウントが失敗し、起動が緊急モードで止まる。tmpfiles は
      # local-fs.target の後に実行されて間に合わないので、マウントの前にこのサービスで作る。
      # 既にあるディレクトリの所有者とパーミッションは変えない。
      systemd.services.${service} = {
        description = "Create the personal folders of ${user.name} on the data disk";
        unitConfig = {
          DefaultDependencies = false;
          RequiresMountsFor = root;
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script =
          "[ -e \"${base}\" ] || install -d -m 0700 -o ${user.name} -g users \"${base}\"\n"
          + lib.concatMapStrings (
            folder:
            "[ -e \"${base}/${folder.name}\" ] || install -d -m 0755 -o ${user.name} -g users \"${base}/${folder.name}\"\n"
          ) folders;
      };
      fileSystems = builtins.listToAttrs (
        map (folder: {
          name = "${user.home}/${folder.directory}";
          value = {
            device = "${base}/${folder.name}";
            fsType = "none";
            options = [
              "bind"
              "x-systemd.requires=${service}.service"
            ];
          };
        }) folders
      );
    };
}
