# 手段: cargo とその子プロセスを、デスクトップより優先度の低い build.slice で動かす（docs/howtouse/cargo-build-slice.md）。
needs = ["linux"]

def writes(rust):
    wrapper = script("cargo-build-slice", concat(
        'cargo_build_slice_busctl="', exe("systemd", "busctl"), '"\n',
        'cargo_build_slice_readlink="', exe("coreutils", "readlink"), '"\n',
        'cargo_build_slice_sleep="', exe("coreutils", "sleep"), '"\n',
        repoText("modules/home-manager/dev/cargo-build-slice.sh"),
    ))
    return [write(rust, build_line = concat('rustc-wrapper = "', wrapper, '"\n'))]

def user_config():
    return {"home": {
        "systemd.user.slices.build.Unit.Description": "Background builds",
        "systemd.user.slices.build.Slice.CPUWeight": 10,
        "systemd.user.slices.build.Slice.MemoryHigh": "70%",
        # rustc 情報をキャッシュすると、再ビルド不要な cargo test はラッパーを経由せずにテストを実行する。
        "home.sessionVariables.CARGO_CACHE_RUSTC_INFO": "0",
    }}
