# 手段: ローカルモデル（PolyStrata）と、その手前のルーター（llm-fallback-router）の待ち受けポートとモデル ID。
# 動かす側・ほかのホストへ届ける側・使う側が同じ値を読む。
{ }:
{
  port = 8080;
  # PolyStrata 自身のポート。直接送った要求は GPU の順番を取らないので、使う側は port の窓口（local_llm.home.nix）を通す。
  engine_port = 8090;
  model = "qwen4-35b-a3b-gsq-rco-iq3_xxs";
  # 返信を日本語に書き直す（translate_claude）。要求の model で切り替わる。
  gemma_model = "gemma-4-26b-a4b-qat-ud-q4_k_xl";
  # モデルを読み込むときに空いている必要がある VRAM（MiB）。仮の値（docs/howtouse/local-llm.md の「必要な VRAM を測る」）。
  # RX 6600 でこの値で動いたが、これより小さい空きで動くかは分かっていない。
  load_vram_mib = 6000;
  # モデルを載せた後も、デスクトップのために空けておく VRAM（MiB）。384 では、画面のバッファを確保できない
  # 失敗（amdgpu の Failed to pin framebuffer）が続いた。上流は、デスクトップと共用する AMD の GPU に 3072 を勧める。
  # 増やすほど、VRAM に載る重みが減って遅くなる。
  reserve_vram_mib = 1536;
  # クライアントに知らせる長さ。Colab の L4 で動く Glimmer の --ctx-size で、これより大きいと、クライアントが圧縮せずに送り、
  # HTTP 400 を繰り返す。ローカルのモデルも、3 ビット量子化のため長いプロンプトで指示を見失うので、同じ値に揃える
  # （docs/howtouse/local-llm.md）。
  context_length = 65536;
  router = {
    port = 8082;
    # ほかのホストに見せるときの経路（serve_local_llm.nixos.nix）。
    path = "/router";
    auto_model = "glimmer-or-qwen4";
    # router.py の PINNED_MODELS。
    colab_model = "colab-glimmer";
    # Colab で動く Glimmer を、colab-glimmer.service がこのポートへ転送する。
    colab_port = 8083;
  };
}
