{ pkgs }:
{
  kind = "machine";
  nixos =
    { host }:
    {
      imports = [
        ../../hosts/nixos-desktop/hardware.nix
        ../../hosts/nixos-desktop/win11.nix
      ];
      boot.kernelParams = [ "btusb.enable_autosuspend=n" ];
      fileSystems.${host.backup_dir} = {
        device = host.data_device;
        fsType = "btrfs";
        options = [
          "subvol=@backup"
          "noatime"
          "compress=zstd"
        ];
      };
      boot.supportedFilesystems = [ "btrfs" ];
      environment.systemPackages = [ pkgs.btrfs-progs ];
    };
  writes =
    { keyd, host }:
    [
      {
        target = "keyd";
        kwargs = {
          default_layers = {
            meta = {
              rightalt = "toggle(turbo)";
            };
            turbo = {
              rightalt = "macro2(${toString host.turbo_interval_ms}, ${toString host.turbo_interval_ms}, macro(rightmouse))";
            };
          };
        };
      }
    ];
}
