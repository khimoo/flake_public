{
  lib,
  stdenvNoCC,
  python3,
  makeWrapper,
  callPackage,
  gpu-queue ? callPackage ../gpu-queue-next { },
}:
stdenvNoCC.mkDerivation {
  pname = "plamo-translate";
  version = "0.3.0";
  src = lib.cleanSource ./.;
  nativeBuildInputs = [
    python3
    makeWrapper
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
    install -Dm644 -t "$out/lib/plamo_translate" plamo_translate/*.py
    substituteInPlace "$out/lib/plamo_translate/queue_client.py" \
      --replace-fail 'GPU_QUEUE = "gpu-queue"' 'GPU_QUEUE = "${lib.getExe gpu-queue}"'
    makeWrapper ${python3.interpreter} "$out/bin/plamo-translate-hook" \
      --set PYTHONPATH "$out/lib" --add-flags "-B -P -m plamo_translate"
    runHook postInstall
  '';
  meta = {
    description = "Claude Code hook that shows English replies in Japanese with a local PLaMo server";
    mainProgram = "plamo-translate-hook";
    platforms = lib.platforms.linux;
  };
}
