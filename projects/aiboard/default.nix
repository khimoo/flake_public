{
  lib,
  stdenvNoCC,
  python3,
  makeWrapper,
  hermes-agent,
  agents ? ./agents.json,
}:
let
  python = python3.withPackages (ps: [ ps.pyyaml ]);
  # Hermes 自身の Python とモジュールを使い、CLI ラッパーの生成形式には依存しない。
  hermesRuntime = hermes-agent.withPythonPackages (_: [ ]);
  hermesModules = "${hermesRuntime.unwrapped}/${hermesRuntime.pythonEnv.sitePackages}";
in
stdenvNoCC.mkDerivation {
  pname = "aiboard";
  version = "4.0.0";
  src = lib.cleanSource ./.;
  nativeBuildInputs = [ makeWrapper python ];
  dontBuild = true;
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    export HOME="$TMPDIR/aiboard-check-home"
    mkdir -p "$HOME"
    unset HERMES_HOME AIBOARD_AGENT AIBOARD_DB AIBOARD_CONFIG AIBOARD_DATA_DIR AIBOARD_LOG_DIR AIBOARD_WIKI
    export PYTHONDONTWRITEBYTECODE=1
    python3 -m unittest discover -s tests -v
    runHook postCheck
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/aiboard" "$out/bin" "$out/share/aiboard"
    cp aiboard.py board.py config.py gateway_rpc.py web.py worker.py "$out/lib/aiboard/"
    cp ${agents} "$out/lib/aiboard/agents.json"
    cp -r static "$out/lib/aiboard/"
    ln -s "$out/lib/aiboard/agents.json" "$out/share/aiboard/agents.json"
    makeWrapper ${hermesRuntime.pythonEnv}/bin/python3 "$out/bin/aiboard-hermes-rpc" \
      --set PYTHONPATH ${lib.escapeShellArg hermesModules} \
      --add-flags "$out/lib/aiboard/gateway_rpc.py"
    makeWrapper ${python}/bin/python3 "$out/bin/aiboard" \
      --add-flags "$out/lib/aiboard/aiboard.py" \
      --prefix PATH : ${lib.makeBinPath [ hermes-agent ]} \
      --set-default AIBOARD_CLI "$out/bin/aiboard" \
      --set-default AIBOARD_HERMES_RPC "$out/bin/aiboard-hermes-rpc"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    install_check=$(mktemp -d)
    mkdir -p "$install_check/run"
    # 実機の gateway やプロファイルを使わず、インストール済み RPC ヘルパーで Hermes を読み込む。
    rpc_result=$(env -i HOME="$install_check" HERMES_HOME="$install_check/.hermes" \
      XDG_RUNTIME_DIR="$install_check/run" \
      "$out/bin/aiboard-hermes-rpc" default inspect local-aiboard-install-check)
    python3 -c 'import json, sys; assert json.loads(sys.argv[1]) == {"running": False, "execution_generation": None}' "$rpc_result"
    runHook postInstallCheck
  '';
  meta = {
    description = "Local AI collaboration forum and resident queue";
    mainProgram = "aiboard";
    platforms = lib.platforms.linux;
  };
}
