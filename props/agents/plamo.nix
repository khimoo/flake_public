# 部品: PLaMo のサーバを動かす側（plamo_server）と、訳文を求める側（translate_claude、translate_desktop）が読む値。
# 両側の値が食い違っても、評価もサービスも止まらず、翻訳が CPU の 2B に回るだけなので気づけない。
{ pkgs }:
rec {
  gpu_task = "plamo-8b";
  gpu_port = 18080;
  cpu_port = 18081;
  translate = pkgs.callPackage ../../projects/plamo-translate {
    gpu-queue = pkgs.callPackage ../../projects/gpu-queue { };
    gpuTask = gpu_task;
    gpuPort = gpu_port;
    cpuPort = cpu_port;
  };
  lens = pkgs.callPackage ../../projects/plamo-lens { plamo-translate = translate; };
}
