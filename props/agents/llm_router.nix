# 手段: ローカルモデルのフォールバックルーター（llm-fallback-router）のポートとモデル ID。
# ルーターを動かす t3code と、ほかのホストへ届ける serve_llm_router・使う側の Hermes が同じ値を読む。
{ }:
{
  port = 8082;
  model = "glimmer-or-qwen4";
}
