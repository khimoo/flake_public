{
  lib,
  stdenvNoCC,
  python3,
  makeWrapper,
  gamemode,
}:
stdenvNoCC.mkDerivation {
  pname = "gpu-queue";
  version = "0.1.0";
  src = lib.cleanSource ./.;
  nativeBuildInputs = [
    makeWrapper
    python3
  ];
  dontBuild = true;
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -v
    runHook postCheck
  '';
  installPhase = ''
    runHook preInstall
    install -Dm644 -t "$out/lib/gpu-queue" gpu_queue.py foreground.py
    makeWrapper ${python3}/bin/python3 "$out/bin/gpu-queue" \
      --add-flags "$out/lib/gpu-queue/gpu_queue.py" \
      --prefix PATH : ${lib.makeBinPath [ gamemode ]}
    runHook postInstall
  '';
  meta = {
    description = "Run GPU jobs one at a time and yield to foreground games and Blender";
    mainProgram = "gpu-queue";
    platforms = lib.platforms.linux;
  };
}
