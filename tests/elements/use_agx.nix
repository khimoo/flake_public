{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
lib.optionalAttrs (system == "x86_64-linux") {
  use_agx-contracts =
    (lib.lazyDerivation {
      derivation =
        let
          host = helpers.nixosHost "test-agx";
          alice = host.home-manager.users.alice.home;
          bob = host.home-manager.users.bob.home;
          isAgx = p: lib.getName p == "agx";
          agx = lib.findFirst isAgx (throw "agx is not installed for alice") alice.packages;
          plugin = alice.file.".gemini/config/plugins/agx-relay".source;
          agy = helpers.inputs.llm-agents.packages.${system}.antigravity-cli;
        in
        assert "${plugin}" == "${agx}/share/agx/agx-relay";
        assert !(lib.any isAgx bob.packages);
        assert !(bob.file ? ".gemini/config/plugins/agx-relay");
        pkgs.runCommand "use_agx-contracts" { } ''
          export HOME="$TMPDIR"
          ${lib.getExe' agy "agy"} plugin validate --strict ${plugin}
          touch "$out"
        '';
    })
    // {
      elements = [ "use_agx" ];
    };
}
