# pstack-t3（config/elements/t3code.star が pkg("pstack-t3") で指す）。
# Starlark からは flake の入力を直接指せないので、ここでパッケージの名前にする。
inputs: final: prev: {
  pstack-t3 = inputs.pstack-t3;
}
