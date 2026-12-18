# ポリシーは Home Manager モジュールが組み立てたパッケージにだけ入り、入力のパッケージを直接起動すると拡張機能の宣言が適用されない。PATH 上の名前で起動する。
{
  lib,
  pkgs,
  inputs,
}:
let
  # Sine のストアに無い mod の theme.json を、Sine が読む mods.json の項目に直す。
  # origin を "store" にすると、sine.allow-unsafe-js を有効にしなくても、この mod の JS だけが読み込まれる。
  # no-updates で、Sine 自身の更新機能が Nix の置いたファイルを書き換えないようにする。
  _MOD_ENTRY = ''
    . + {
      id: $id,
      enabled: true,
      "no-updates": true,
      origin: "store",
      style: {chrome: (.style.chrome // ""), content: (.style.content // "")}
    } | if .readme then .readme |= (split("/") | last) else . end'';
  # Sine のストアに無い mod（mods は「mod の ID: ソース」）を、プロファイルの sine-mods に置いて mods.json に登録する。
  storeLessMods =
    {
      user,
      profile,
      mods,
    }:
    let
      modsDir = "${user.home}/.config/zen/${profile}/chrome/sine-mods";
      modsFile = "${modsDir}/mods.json";
      jq = lib.getExe' pkgs.jq "jq";
      register =
        id: source:
        "  entry=$(${jq} -c --arg id ${id} '${_MOD_ENTRY}' ${source}/theme.json)\n"
        + "  ${jq} --argjson e \"$entry\" '.[$e.id] = $e' \"${modsFile}\" > \"${modsFile}.tmp\"\n"
        + "  mv \"${modsFile}.tmp\" \"${modsFile}\"\n";
    in
    {
      home.file = lib.mapAttrs' (
        id: source:
        lib.nameValuePair ".config/zen/${profile}/chrome/sine-mods/${id}" {
          inherit source;
          recursive = true;
        }
      ) mods;
      # zen-browser-flake の sine.mods の処理（activation の zen-browser-<プロファイル>）も mods.json を書き換えるので、その後に足す。
      home.activation.zenStoreLessSineMods =
        lib.hm.dag.entryAfter
          [
            "writeBoundary"
            "zen-browser-${profile}"
          ]
          (
            ''
              if [ -z "''${DRY_RUN_CMD:-}" ]; then
                mkdir -p "${modsDir}"
                [ -f "${modsFile}" ] || echo "{}" > "${modsFile}"
            ''
            + lib.concatStrings (lib.mapAttrsToList register mods)
            + ''
              fi
            ''
          );
    };
in
{
  public =
    { }:
    {
      command = "zen-beta";
      desktop = "zen-beta.desktop";
    };
  home =
    { user, browser_common }:
    {
      imports = [ inputs.zen-browser.homeModules.beta ];
      programs.zen-browser.enable = true;
      programs.zen-browser.profiles.default = {
        isDefault = true;
        settings = browser_common.settings // {
          # ワークスペースとピン留めタブは Sync で同期する。モジュールの spaces と pins は switch のたびに UI での変更を戻すので使わない。
          "services.sync.engine.spaces" = true;
          # Zen 独自の文言の日本語訳は半分ほどが英語のままで、誤訳もある。
          "intl.locale.requested" = "en-US";
        };
        sine = {
          enable = true;
          # Sine のストアにある mod の ID。ストアに無い mod は storeLessMods に書く。
          mods = [ "Zenslop" ];
        };
      };
      programs.zen-browser.policies.ExtensionSettings = builtins.mapAttrs (_: slug: {
        installation_mode = "normal_installed";
        install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
      }) browser_common.extensions;
    }
    // storeLessMods {
      inherit user;
      profile = "default";
      mods = {
        # Pane（タブの分割と入れ替え）。flake の入力 zen-pane-manager で revision を固定する。
        zen-pane-manager = pkgs.zen-pane-manager;
      };
    };
}
