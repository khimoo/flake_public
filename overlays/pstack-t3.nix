# pstack-t3（props/agents/t3code_standalone.home.nix が pkgs.pstack-t3 で指す）。
# コンポーネント定義は flake の入力を直接指せないので、ここでパッケージの名前にする。
inputs: final: prev: {
  pstack-t3 = inputs.pstack-t3;
}
