# 手段: Gemini Decisions API（gemini-decision-1）を端末やスクリプトから呼ぶ CLI（gemini-decide）を入れる。
# API キーは既定で personal_files が配る ~/.config/gemini/api-key を読み、環境変数や --api-key-file でも切り替えられる。

def user_config(user):
    app = shellAppEnv(
        "gemini-decide",
        [pkg("python3")],
        {
            "GEMINI_DECISIONS_DEFAULT_KEY_FILE": user.home + "/.config/gemini/api-key",
        },
        concat('exec python3 "', repoPath("modules/home-manager/dev/gemini-decide.py"), '" "$@"\n'),
    )
    return {"home": {"home.packages": [app]}}
