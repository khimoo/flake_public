#!@bash@
set -u

backend=(--gpu-backend vulkan)
for arg in "$@"; do
  case $arg in
    --) break ;;
    --gpu-backend)
      backend=()
      break
      ;;
  esac
done

export BLENDER_SYSTEM_SCRIPTS=@scripts@${BLENDER_SYSTEM_SCRIPTS:+:$BLENDER_SYSTEM_SCRIPTS}

# GameMode pins the process that requests it to the cores in pin_cores, so a helper requests it instead of Blender.
# 起動中に無視され得る SIGINT は使わない。設定前に親が終了した場合は新しい Bash の PPID で検出する。
@setpriv@ --pdeathsig KILL @bash@ -c '
  [[ $PPID == "$1" ]] || exit 0
  exec @gamemoded@ -r
' blender-gamemode "$$" </dev/null >/dev/null 2>&1 &

exec @blender@ "${backend[@]}" "$@"
