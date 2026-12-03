# 目的: sshfs で別の PC のファイルを編集する。
requires = ["lan_ssh_key"]
def config():
    # sshfs が root でないユーザーのマウントに使う fusermount3 の wrapper を作る。
    return {"nixos": {"programs.fuse.enable": True}}
def user_config():
    return {"home": {"home.packages": [pkg("sshfs")]}}
