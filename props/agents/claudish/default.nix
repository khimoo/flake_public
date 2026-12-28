# claudish-to-english（返信を読みやすい文に書き直す Claude Code のフック）を、ローカルの Gemma 4 で動かす。
# 上流のプラグインとしては入れない。プラグインの hooks.json は 60 秒で打ち切るので、GPU の順番を待てない。
{
  lib,
  applyPatches,
  fetchFromGitHub,
  symlinkJoin,
  writeShellApplication,
  bash,
  coreutils,
  curl,
  findutils,
  gawk,
  gnugrep,
  gnused,
  jq,
  python3,
  plamo-translate,
  model,
  url,
}:
let
  src = applyPatches {
    name = "claudish-to-english-src";
    src = fetchFromGitHub {
      owner = "gvzdv";
      repo = "claudish-to-english";
      # v0.10.0
      rev = "346702bbe0aaaae08cb45e8959c11a55cd476f88";
      hash = "sha256-Aypqr+2SUKrLdxvfVJVq6QPFH3TjY+6o3mXAe9DiKSE=";
    };
    # 短い文とやさしい言葉で書き直させる上流の指示は、返信の細部まで削る。
    patches = [ ./keep-details.patch ];
  };

  runtimeInputs = [
    bash
    coreutils
    curl
    findutils
    gawk
    gnugrep
    gnused
    jq
  ];
  settings = ''
    export CLAUDISH_PROVIDER=openai
    export CLAUDISH_OPENAI_URL=${lib.escapeShellArg url}
    export CLAUDISH_OPENAI_EFFORT=none
    export CLAUDISH_MODEL=${lib.escapeShellArg model}
    export CLAUDISH_LANG=Japanese
    export CLAUDISH_MODE=replace
    export CLAUDISH_MIN_CHARS=1
    # 鍵をローカルのサーバに送らない。
    unset OPENAI_API_KEY CLAUDISH_OPENAI_KEY
  '';

  hook = writeShellApplication {
    name = "claudish-hook";
    runtimeInputs = runtimeInputs ++ [ plamo-translate ];
    text = ''
      ${settings}
      # PolyStrata は、GPU の順番が来るまで要求を待たせる。フックの制限時間（docs/howtouse/local-llm.md）より短くする。
      # 超えると、Claude Code が打ち切り、端末には返信の最後の部分だけが英語で出る。
      export CLAUDISH_TIMEOUT=14000
      # 書きかけの返信を、ほかのユーザーが読める /tmp に置かない。
      export TMPDIR=$XDG_RUNTIME_DIR
      export CLAUDISH_SOURCE=${src}
      PYTHONPATH=${plamo-translate}/lib exec ${python3.interpreter} -B ${./hook.py}
    '';
  };

  text = writeShellApplication {
    name = "claudish-text";
    inherit runtimeInputs;
    text = ''
      ${settings}
      # Hermes がプラグインを打ち切る時間（serve_hermes.nixos.nix）より短くする。打ち切られると、Hermes は次の 1 分間も呼ばない。
      export CLAUDISH_MD_TIMEOUT=55
      export TMPDIR=$XDG_RUNTIME_DIR
      export CLAUDISH_SOURCE=${src}
      PYTHONPATH=${plamo-translate}/lib exec ${python3.interpreter} -B ${./text.py}
    '';
  };

  ctl = writeShellApplication {
    name = "claudish-ctl";
    inherit runtimeInputs;
    text = ''
      ${settings}
      exec bash ${src}/claudish-ctl.sh "$@"
    '';
  };

  # GPU を待っている返信は会話を止めるので、/translator は使えない。端末からも切り替えられるようにする。
  translator = writeShellApplication {
    name = "claude-translator";
    runtimeInputs = [ coreutils ];
    text = ''
      chosen=$HOME/.claude/translator-plamo
      case "''${1:-}" in
        plamo) touch "$chosen" ;;
        gemma) rm -f "$chosen" ;;
        "") ;;
        *)
          echo "usage: claude-translator [gemma|plamo]" >&2
          exit 2
          ;;
      esac
      if [ -e "$chosen" ]; then echo plamo; else echo gemma; fi
    '';
  };
in
symlinkJoin {
  name = "claudish-to-english-0.10.0";
  paths = [
    hook
    text
    ctl
    translator
  ];
  passthru = { inherit src; };
  meta = {
    description = "Rewrite replies in readable Japanese with the local Gemma 4";
    homepage = "https://github.com/gvzdv/claudish-to-english";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
