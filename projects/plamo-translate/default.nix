{
  lib,
  stdenvNoCC,
  python3,
}:
stdenvNoCC.mkDerivation {
  pname = "plamo-translate";
  version = "0.1.0";
  src = lib.cleanSource ./.;
  nativeBuildInputs = [
    (python3.withPackages (ps: [
      ps.pyyaml
      ps.ruamel-yaml
    ]))
  ];
  dontBuild = true;
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -v
    runHook postCheck
  '';
  # The output is the plugin directory itself, ready to link as ~/.hermes/plugins/plamo-translate.
  installPhase = ''
    runHook preInstall
    install -Dm644 -t "$out" plamo_translate/*.py plamo_translate/plugin.yaml
    runHook postInstall
  '';
  meta = {
    description = "Hermes plugin that translates English model replies into Japanese with a local PLaMo server";
    platforms = lib.platforms.linux;
  };
}
