# 手段: このホストの Nix のビルドを、自分用サーバ（serve_builds）に任せる（クライアントの側）。
# 同時に何ジョブ送るか。上限は任せる先のホストが自分の max-jobs でかけるので、ここでは多めに送る。
{ lib }:
let
  maxJobs = 32;
  baseFeatures = [
    "benchmark"
    "big-parallel"
  ];
  # kvm と nixos-test は、任せる先のホストが serve_kvm_builds（needs = ["local_kvm"]）を持つときだけ載せる。
  kvmFeatures = [
    "kvm"
    "nixos-test"
  ];
  builderOf =
    find_home_server:
    find_home_server.services.serve_builds or (throw "remote_build: no server runs serve_builds");
in
{
  nixos =
    { host, find_home_server }:
    if (builderOf find_home_server).host == host.hostname then
      throw "remote_build: this host is the home server"
    else
      {
        nix.distributedBuilds = true;
        nix.settings = {
          builders-use-substitutes = true;
        }
        // lib.optionalAttrs (!(host.local_builds or true)) { max-jobs = 0; };
      };
  user_nixos =
    {
      user,
      machines,
      find_home_server,
      lan_ssh_key,
    }:
    let
      builder = builderOf find_home_server;
      kvm = find_home_server.services.serve_kvm_builds or null;
      features = baseFeatures ++ lib.optionals (kvm != null && kvm.host == builder.host) kvmFeatures;
    in
    {
      nix.buildMachines = [
        {
          hostName = builder.tailnet;
          protocol = "ssh-ng";
          inherit (machines.all.${builder.host}) system;
          inherit maxJobs;
          supportedFeatures = features;
          # nix-daemon は root で動き、root の ~/.ssh には共有鍵がないので、このユーザーの鍵を絶対パスで渡す。
          sshKey = lan_ssh_key.path;
        }
      ];
      # --build-host で取り戻す成果物も、自分用サーバから --target-host で送られてくるシステムも、署名がない。
      # nix-copy-closure はユーザーとして取り込むので、ユーザーを信頼しないと取り込みを拒否される。
      nix.settings.trusted-users = [ user.name ];
    };
}
