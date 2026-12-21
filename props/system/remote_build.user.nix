# 手段: このホストの Nix のビルドを、自分用サーバ（serve_builds）に任せる（クライアントの側）。
# 同時に何ジョブ送るか。上限は任せる先のホストが自分の max-jobs でかけるので、ここでは多めに送る。
name: server: features:
{
  lib,
  host,
  machines,
  ...
}:
let
  user = builtins.head (builtins.filter (u: u.name == name) host.users);
  ssh = import ../network/ssh.nix { inherit lib; };
  maxJobs = 32;
in
{
  nix.buildMachines = [
    {
      hostName = ssh.tailnet server;
      protocol = "ssh-ng";
      inherit (machines.${server}) system;
      inherit maxJobs;
      supportedFeatures = features;
      # nix-daemon は root で動き、root の ~/.ssh には共有鍵がないので、このユーザーの鍵を絶対パスで渡す。
      sshKey = ssh.key_path user;
    }
  ];
  # --build-host で取り戻す成果物も、自分用サーバから --target-host で送られてくるシステムも、署名がない。
  # nix-copy-closure はユーザーとして取り込むので、ユーザーを信頼しないと取り込みを拒否される。
  nix.settings.trusted-users = [ name ];
}
