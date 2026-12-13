# 手段: エコーキャンセルを仮想スピーカー（Echo-Cancel Sink）経由にし、通常の再生中にマイクと AEC が動くのを防ぐ。
def writes(call_audio):
    return [write(call_audio, virtual_sink = True)]
