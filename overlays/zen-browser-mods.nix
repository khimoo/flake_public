# Zen の Sine mod のうち、Sine のストアに無く flake の入力で固定するもの（props/browser/zen_browser.nix が pkgs.… で指す）。
# コンポーネント定義は flake の入力を直接指せないので、ここでパッケージの名前にする。
inputs: final: prev: {
  zen-pane-manager = inputs.zen-pane-manager;
}
