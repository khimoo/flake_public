{
  lib,
  stdenvNoCC,
  python3,
  makeWrapper,
  coreutils,
  gnugrep,
  quickshell,
  wl-clipboard,
  gpu-queue,
  gpuTask,
  gpuPort,
  cpuPort,
}:
let
  python = python3.withPackages (ps: [ ps.rapidocr ]);
in
stdenvNoCC.mkDerivation {
  pname = "plamo-translate";
  version = "0.4.0";
  src = lib.cleanSource ./.;
  # A program that only translates text does not need the window and the text reader.
  outputs = [
    "out"
    "library"
  ];
  nativeBuildInputs = [
    python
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
    install -Dm644 -t "$library/lib/plamo_translate" plamo_translate/*.py
    substituteInPlace "$library/lib/plamo_translate/queue_client.py" \
      --replace-fail 'GPU_QUEUE = "gpu-queue"' 'GPU_QUEUE = "${lib.getExe gpu-queue}"' \
      --replace-fail '_GPU_TASK = "plamo-8b"' '_GPU_TASK = "${gpuTask}"' \
      --replace-fail '_GPU_PORT = 18080' '_GPU_PORT = ${toString gpuPort}' \
      --replace-fail '_CPU_PORT = 18081' '_CPU_PORT = ${toString cpuPort}'

    install -Dm644 -t "$out/lib/plamo_paste" plamo_paste/*.py
    install -Dm644 -t "$out/share/plamo-paste" window/*.qml
    makeWrapper ${python.interpreter} "$out/libexec/plamo-paste-backend" \
      --set PYTHONPATH "$out/lib:$library/lib" --add-flags "-B -P -m plamo_paste"
    install -Dm755 window/plamo-paste-read.sh "$out/libexec/plamo-paste-read"
    install -Dm755 window/plamo-paste.sh "$out/bin/plamo-paste"
    for program in bin/plamo-paste libexec/plamo-paste-read; do
      wrapProgram "$out/$program" \
        --prefix PATH : ${
          lib.makeBinPath [
            coreutils
            gnugrep
            quickshell
            wl-clipboard
          ]
        } \
        --set PLAMO_PASTE_BACKEND "$out/libexec/plamo-paste-backend" \
        --set PLAMO_PASTE_QML "$out/share/plamo-paste/paste.qml" \
        --set PLAMO_PASTE_READ "$out/libexec/plamo-paste-read"
    done
    runHook postInstall
  '';
  meta = {
    description = "Translates pasted text and images between English and Japanese with a local PLaMo server";
    mainProgram = "plamo-paste";
    platforms = lib.platforms.linux;
  };
}
