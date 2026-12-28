{ ... }:
let
  failure_notify = import ../system/failure_notify.nix { };
in
{
  systemd.user.services.memex-sync.Unit.OnFailure = failure_notify.on_failure;
  services.memex.sync = {
    enable = true;
    autoSync = true;
  };
}
