# gpu-queue に渡す、PolyStrata に GPU を空けさせるコマンド。0 なら空いている。それ以外なら、まだ使っている。
{
  writeShellApplication,
  coreutils,
  curl,
  jq,
}:
writeShellApplication {
  name = "polystrata-release";
  runtimeInputs = [
    coreutils
    curl
    jq
  ];
  text = ''
    url=http://127.0.0.1:8080
    code=0
    status=$(curl -s --max-time 5 "$url/v1/status") || code=$?
    # 7 は接続の拒否。PolyStrata が動いていないので、GPU は使われていない。
    [ "$code" != 7 ] || exit 0
    [ "$code" = 0 ] || exit 1
    if jq -e '.loaded == false' <<<"$status" >/dev/null; then exit 0; fi
    # 作業者がツールを動かす間も要求は途切れる。そのたびに降ろすと、再読み込みと会話のキャッシュの作り直しが要る。
    jq -e --argjson now "$(date +%s)" '
      .activity.in_flight == 0 and $now - (.activity.last_request_at // .started) >= 120
    ' <<<"$status" >/dev/null
    curl -s --fail --max-time 50 -o /dev/null -H 'Content-Type: application/json' -d '{}' "$url/unload"
  '';
}
