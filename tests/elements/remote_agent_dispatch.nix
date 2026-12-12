{ lib, pkgs, ... }:
{
  remote-agent-dispatch =
    (lib.lazyDerivation {
      derivation = pkgs.runCommand "remote-agent-dispatch" {
        nativeBuildInputs = [ pkgs.python3 pkgs.bash ];
        DISPATCH_UNDER_TEST = ../.. + "/modules/home-manager/dev/remote-agent-dispatch.py";
        QUOTA_UNDER_TEST = ../.. + "/modules/home-manager/dev/agent-quota.py";
      } ''
        python ${../remote-agent-dispatch.py}
        touch "$out"
      '';
    })
    // {
      elements = [ "remote_agent_dispatch" ];
    };
}
