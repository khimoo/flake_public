pragma Singleton

import Quickshell

Singleton {
    // オーバーレイ（qml-overlay-compositor）の中から開くアプリやダイアログは、オーバーレイを閉じた後に使うので外側の Niri に出す。
    readonly property string outerDisplay: Quickshell.env("OUTER_WAYLAND_DISPLAY") || ""

    function run(context) {
        var ctx = context.command !== undefined ? Object.assign({}, context) : { command: context };
        if (outerDisplay !== "")
            ctx.environment = Object.assign({}, ctx.environment || {}, { WAYLAND_DISPLAY: outerDisplay });
        Quickshell.execDetached(ctx);
    }
}
