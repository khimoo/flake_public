{ lib, pkgs }:
{
  writes =
    { gpu_queue }:
    let
      llama = pkgs.callPackage ./llama-cpp-vulkan { };
      server = pkgs.writeShellScript "plamo-server" (
        "exec ${llama}/bin/llama-server -m \"$HOME/.local/share/plamo/plamo-3-translate-8b-Q4_K_M.gguf\" -c 2048 -np 1 --cache-type-k q8_0 --cache-type-v q8_0 --host 127.0.0.1 --port 18080 --alias plamo-3-translate --jinja --no-prefill-assistant\n"
      );
    in
    [
      {
        target = "gpu_queue";
        kwargs = {
          server = server;
        };
      }
    ];
  home =
    { }:
    let
      plugin = pkgs.callPackage ../../projects/plamo-translate { };
      python = pkgs.python3.withPackages (ps: [ ps.ruamel-yaml ]);
    in
    {
      home.file.".hermes/plugins/plamo-translate".source = plugin;
      home.activation.plamoTranslate = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        lib.concatStrings [
          "if [ -z \"\${DRY_RUN_CMD:-}\" ]; then\n  "
          python
          "/bin/python3 "
          plugin
          ''
            /configure.py "$HOME/.hermes/config.yaml"
            fi
          ''
        ]
      );
    };
}
