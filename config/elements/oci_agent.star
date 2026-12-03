# 手段: AI エージェントが Oracle Cloud（OCI）を操作する `oci-agent` コマンドを入れる。
# OCI のユーザー hermes-agent（コンピュート・ネットワーク・ストレージだけを操作できる）の API キーで動く。
# 鍵と設定は秘密から ~/.config/oci-agent/ に置き、人がブラウザで入る `oci session authenticate` の ~/.oci とは分ける。
requires = ["secrets"]

def _dir(user):
    return user.home + "/.config/oci-agent"

def user_config(user):
    app = shellAppEnv(
        "oci-agent",
        [pkg("oci-cli")],
        {
            "OCI_CLI_CONFIG_FILE": _dir(user) + "/config",
            "OCI_CLI_PROFILE": "DEFAULT",
            "SUPPRESS_LABEL_WARNING": "True",
        },
        'exec oci "$@"\n',
    )
    return {"home": {"home.packages": [app]}}

def writes(user, secrets):
    return [
        write(secrets, {"secret": "oci_hermes_agent_api_key", "path": _dir(user) + "/key.pem", "mode": "600"}),
        write(secrets, {"secret": "oci_hermes_agent_config", "path": _dir(user) + "/config", "mode": "600"}),
    ]
