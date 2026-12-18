{
  writes =
    { memex }:
    [
      {
        target = "memex";
        value = {
          sync = true;
        };
      }
    ];
  home =
    { failure_notify }:
    {
      systemd.user.services.memex-sync.Unit.OnFailure = failure_notify.on_failure;
    };
}
