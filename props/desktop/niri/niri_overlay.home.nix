# 道具: キー 1 回で開閉する Niri のオーバーレイ（khimoo/niri の overlay ブランチ）。
# モニターごとに通常のワークスペースとは別の横スクロールの列を持つ。新しいウィンドウは見えている層に開き、
# Mod+Shift+D で層を移す。前回の配置は restore_desktop_session が戻す（docs/howtouse/overlay.md）。
# 通知は同じハブのプロセスが受け、オーバーレイを閉じていても右上にポップアップを出す。
# 全画面の layer-shell のハブ（quickshell_hub）に戻すときは、desktop.dsl の niri_overlay を quickshell_hub に替える。
{ pkgs, ... }:
let
  _DRAFT_DIR = "props/desktop/niri/draft";
  # (match の条件, 追加の設定)。どのウィンドウも、画面共有中に Vault・クリップボード履歴・メールが映り込まないよう隠す。
  _WINDOWS = [
    [
      "app-id=r#\"^org\\.quickshell$\"# title=r#\"^Hub$\"#"
      [ "default-column-width { fixed 880; }" ]
    ]
    [
      "app-id=r#\"(?i)^twindesk$\"#"
      [ ]
    ]
    [
      "app-id=r#\"(?i)^(org\\.mozilla\\.)?thunderbird$\"#"
      [ ]
    ]
    [
      "app-id=r#\"(?i)^discord$\"#"
      [ ]
    ]
    [
      "app-id=r#\"(?i)^slack$\"#"
      [ ]
    ]
    [
      "app-id=r#\"^draft$\"#"
      [ ]
    ]
    [
      "app-id=r#\"^qml-media-pinboard$\"#"
      [ "draw-border-with-background false" ]
    ]
    [
      "app-id=r#\"^ng-pin-edit$\"#"
      [ "open-floating true" ]
    ]
  ];
  _window_rule =
    { match, extra }:
    let
      nodes = [
        ("match " + match)
        "block-out-from \"screencast\""
      ]
      ++ extra;
    in
    (
      ''
        window-rule {
      ''
      + builtins.concatStringsSep "" (map (node: ("    " + node) + "\n") nodes)
    )
    + "}";
  ng = import ../../editor/ng.nix { inherit pkgs; };
  draft = pkgs.writeShellApplication {
    name = "draft";
    runtimeInputs = [ ng.package ];
    runtimeEnv = {
      draft_lua = pkgs.writeText "draft.lua" (builtins.readFile (../../.. + "/${_DRAFT_DIR}/draft.lua"));
    };
    text = builtins.readFile (../../.. + "/${_DRAFT_DIR}/draft.sh");
  };
  pin_edit = pkgs.writeShellApplication {
    name = "ng-pin-edit";
    runtimeInputs = [ ng.package ];
    text = builtins.readFile (../../.. + "/${_DRAFT_DIR}/ng-pin-edit.sh");
  };
  toggle_hub = pkgs.writeShellApplication {
    name = "niri-toggle-hub";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      hub="$(niri msg --json windows | jq -c 'map(select(.app_id == "org.quickshell" and .title == "Hub")) | first // empty')"
      if [[ -z "$hub" ]]; then
        echo "niri-toggle-hub: the hub window is not open" >&2
        exit 1
      fi
      if jq -e .is_focused <<< "$hub" > /dev/null; then
        niri msg action close-overlay
      else
        niri msg action focus-window --id "$(jq .id <<< "$hub")"
      fi
    '';
  };
in
{
  home.packages = [
    draft
    pin_edit
    toggle_hub
  ];
  home.sessionVariables.QML_MEDIA_PINBOARD_TEXT_EDITOR = "ng-pin-edit %f";
  # ハブと niri-session-restore は .desktop から起動コマンドを探す。
  xdg.desktopEntries = {
    draft = {
      name = "下書き";
      exec = "draft";
      icon = "ng";
      categories = [ "Utility" ];
    };
    qml-media-pinboard = {
      name = "Media Pinboard";
      exec = "qml-media-pinboard";
      icon = "folder-pictures";
      categories = [ "Utility" ];
    };
  };
  local.niri_config.niri_overlay = [
    {
      binds = [
        "Mod pass-through=false { release { spawn \"niri-toggle-hub\"; }; }"
        "Mod+D { toggle-overlay; }"
        "Mod+Shift+D { toggle-window-overlay; }"
      ];
      recent_windows_binds = [
        "Alt+Tab { next-window; }"
        "Alt+Shift+Tab { previous-window; }"
        "Alt+grave { next-window filter=\"app-id\"; }"
        "Alt+Shift+grave { previous-window filter=\"app-id\"; }"
        "Mod+Tab { next-window scope=\"overlay\"; }"
        "Mod+Shift+Tab { previous-window scope=\"overlay\"; }"
        "Mod+grave { next-window scope=\"overlay\" filter=\"app-id\"; }"
        "Mod+Shift+grave { previous-window scope=\"overlay\" filter=\"app-id\"; }"
      ];
      window_rules = map (
        p:
        let
          match = builtins.elemAt p 0;
          extra = builtins.elemAt p 1;
        in
        _window_rule {
          match = match;
          extra = extra;
        }
      ) _WINDOWS;
    }
  ];
}
