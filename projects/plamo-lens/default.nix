{
  lib,
  stdenvNoCC,
  python3,
  makeWrapper,
  callPackage,
  coreutils,
  gnugrep,
  grim,
  jq,
  quickshell,
  util-linux,
  wl-clipboard,
  plamo-translate ? callPackage ../plamo-translate { },
}:
let
  python = python3.withPackages (ps: [ ps.rapidocr ]);
in
stdenvNoCC.mkDerivation {
  pname = "plamo-lens";
  version = "0.1.0";
  src = lib.cleanSource ./.;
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
    install -Dm644 -t "$out/lib/plamo_lens" plamo_lens/*.py
    install -Dm644 -t "$out/share/plamo-lens" *.qml
    makeWrapper ${python.interpreter} "$out/libexec/plamo-lens-backend" \
      --set PYTHONPATH "$out/lib:${plamo-translate}/lib" --add-flags "-B -P -m plamo_lens"
    install -Dm755 plamo-paste-read.sh "$out/libexec/plamo-paste-read"
    for command in plamo-lens plamo-paste; do
      install -Dm755 "$command.sh" "$out/bin/$command"
    done
    for program in bin/plamo-lens bin/plamo-paste libexec/plamo-paste-read; do
      wrapProgram "$out/$program" \
        --prefix PATH : ${
          lib.makeBinPath [
            coreutils
            gnugrep
            grim
            jq
            quickshell
            util-linux
            wl-clipboard
          ]
        } \
        --set PLAMO_LENS_BACKEND "$out/libexec/plamo-lens-backend" \
        --set PLAMO_LENS_QML "$out/share/plamo-lens/lens.qml" \
        --set PLAMO_PASTE_QML "$out/share/plamo-lens/paste.qml" \
        --set PLAMO_PASTE_READ "$out/libexec/plamo-paste-read"
    done
    runHook postInstall
  '';
  meta = {
    description = "Translates a part of the screen, or a pasted text or image, with a local PLaMo server";
    mainProgram = "plamo-lens";
    platforms = lib.platforms.linux;
  };
}
