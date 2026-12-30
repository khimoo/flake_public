attachmentsRepository: desksRepository:
{ inputs, ... }:
let
  inherit (import ../system/failure_notify.nix { }) on_failure;
in
{
  imports = [ inputs.memex-nix.homeModules.reading-in-memex ];
  services.reading-desk.inMemex = true;
  services.library-sync.collections = {
    attachments.repository = attachmentsRepository;
    desks.repository = desksRepository;
  };
  systemd.user.services = {
    attachments-sync.Unit.OnFailure = on_failure;
    attachments-backup.Unit.OnFailure = on_failure;
    desks-sync.Unit.OnFailure = on_failure;
    desks-backup.Unit.OnFailure = on_failure;
  };
}
