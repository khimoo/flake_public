{ ... }:
let
  failure_notify = import ../system/failure_notify.nix { };
in
{
  systemd.user.services.memex-sync.Unit.OnFailure = failure_notify.on_failure;
  local.memex = {
    sync = true;
  };
}
