{
  lib,
  rustPlatform,
  coreutils,
  systemd,
}:
rustPlatform.buildRustPackage {
  pname = "gpu-queue";
  version = "0.2.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
    ];
  };
  cargoLock.lockFile = ./Cargo.lock;
  env = {
    GPU_QUEUE_ENV = lib.getExe' coreutils "env";
    GPU_QUEUE_SYSTEMCTL = lib.getExe' systemd "systemctl";
    GPU_QUEUE_SYSTEMD_RUN = lib.getExe' systemd "systemd-run";
    GPU_QUEUE_TIMEOUT = lib.getExe' coreutils "timeout";
  };
  meta = {
    description = "Run declared GPU tasks one at a time, when enough VRAM is free";
    mainProgram = "gpu-queue";
    platforms = lib.platforms.linux;
  };
}
