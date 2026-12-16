{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  makeWrapper,
  python3,
  curl,
  openssl,
  libsecret,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "agx";
  version = "1.2.0";

  src = fetchFromGitHub {
    owner = "xsser";
    repo = "agx";
    rev = "cf9a046050dd5c9446b193e6bcb0d0b86148cc22";
    hash = "sha256-VGEAl/Yho0CuaDBIxmSOHyqlGP1lkZLoL1kUYclases=";
  };

  nativeBuildInputs = [
    makeWrapper
    python3
  ];

  buildPhase = ''
    runHook preBuild
    python3 -B scripts/pack.py
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm444 bin/agx "$out/share/agx/agx.pyz"
    makeWrapper ${python3.interpreter} "$out/bin/agx" \
      --add-flags "-B $out/share/agx/agx.pyz" \
      --prefix PATH : ${
        lib.makeBinPath [
          curl
          openssl
          libsecret
        ]
      }

    # アカウント状態のない AGX_HOME で生成すると、オフライン標準プリセットのプラグインになる。
    HOME="$TMPDIR" AGX_HOME="$TMPDIR/agx" LANG=ja_JP.UTF-8 \
      "$out/bin/agx" mcp-agent build --output "$out/share/agx/agx-relay"
    plugin="$out/share/agx/agx-relay"
    # 生成物は PATH 上の agx と python3 を探して起動する。GUI や MCP の最小 PATH でも動くよう store のパスに固定する。
    python3 -B - "$plugin/mcp_config.json" "$out/bin/agx" <<'PY'
    import json, sys
    path, agx = sys.argv[1:]
    with open(path, encoding="utf-8") as f:
        config = json.load(f)
    config["mcpServers"]["gemini"] = {"command": agx, "args": ["mcp-serve"]}
    with open(path, "w", encoding="utf-8") as f:
        json.dump(config, f, ensure_ascii=False, indent=2)
        f.write("\n")
    PY
    rm "$plugin/scripts/mcp_entry.py"
    substituteInPlace "$plugin/hooks.json" \
      --replace-fail '"python3 -B ' '"${python3.interpreter} -B '
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR" AGX_HOME="$TMPDIR/agx-check"
    "$out/bin/agx" --version | grep -F '${finalAttrs.version}'
    "$out/bin/agx" --help > /dev/null
    python3 -B - "$out" <<'PY'
    import json, sys
    from pathlib import Path
    out = Path(sys.argv[1])
    plugin = out / "share/agx/agx-relay"
    for name in ("plugin.json", "mcp_config.json", "hooks.json"):
        json.loads((plugin / name).read_text(encoding="utf-8"))
    gemini = json.loads((plugin / "mcp_config.json").read_text())["mcpServers"]["gemini"]
    assert gemini == {"command": str(out / "bin/agx"), "args": ["mcp-serve"]}, gemini
    hook = json.loads((plugin / "hooks.json").read_text())["gemini-web-subagent-relay"]["PreInvocation"][0]["command"]
    assert hook.startswith("/nix/store/") and hook.endswith(" -B ./scripts/pre_invocation.py"), hook
    assert (plugin / "skills/gemini-web/SKILL.md").is_file()
    PY
    runHook postInstallCheck
  '';

  meta = {
    description = "Bridge Gemini Web to MCP, Antigravity subagents, and a local model gateway";
    homepage = "https://github.com/xsser/agx";
    license = lib.licenses.mit;
    mainProgram = "agx";
    platforms = lib.platforms.linux;
  };
})
