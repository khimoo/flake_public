{ lib, ... }:
{
  options.local.hermes.mode = lib.mkOption {
    type = lib.types.enum [
      "local_hermes"
      "serve_hermes"
    ];
    description = "このホストの /etc/hermes/config.yaml を書く規則。1 台で選べるのは、どちらか 1 つだけ";
  };
}
