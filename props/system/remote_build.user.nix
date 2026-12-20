# 手段: このホストの Nix のビルドを、自分用サーバ（serve_builds）に任せる（クライアントの側）。
# 同時に何ジョブ送るか。上限は任せる先のホストが自分の max-jobs でかけるので、ここでは多めに送る。
name:
{
  lib,
  host,
  machines,
  selections,
  ...
}:
let
  user = builtins.head (builtins.filter (u: u.name == name) host.users);
  maxJobs = 32;
  baseFeatures = [
    "benchmark"
    "big-parallel"
  ];
  # kvm と nixos-test は、任せる先のホストが serve_kvm_buildsを持つときだけ載せる。
  kvmFeatures = [
    "kvm"
    "nixos-test"
  ];
  builderOf =
    find_home_server:
    find_home_server.services.serve_builds or (throw "remote_build: no server runs serve_builds");
  find_home_server = import ../network/find_home_server.nix { inherit lib selections; };
  lan_ssh_key = import ../network/lan_ssh_key.nix { inherit lib selections user; };
  builder = builderOf find_home_server;
  kvm = find_home_server.services.serve_kvm_builds or null;
  features = baseFeatures ++ lib.optionals (kvm != null && kvm.host == builder.host) kvmFeatures;
in
{
  nix.buildMachines = [
    {
      hostName = builder.tailnet;
      protocol = "ssh-ng";
      inherit (machines.${builder.host}) system;
      inherit maxJobs;
      supportedFeatures = features;
      # nix-daemon は root で動き、root の ~/.ssh には共有鍵がないので、このユーザーの鍵を絶対パスで渡す。
      sshKey = lan_ssh_key.path;
    }
  ];
  # --build-host で取り戻す成果物も、自分用サーバから --target-host で送られてくるシステムも、署名がない。
  # nix-copy-closure はユーザーとして取り込むので、ユーザーを信頼しないと取り込みを拒否される。
  nix.settings.trusted-users = [ name ];
}
