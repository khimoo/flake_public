# キーボードを掴むのを、SDL_Grab のホットキーを押した直後のショートカット一回だけにする FreeRDP。
# マウスがウィンドウに入っても掴まず、ホットキーのあとに押したキーがすべて離されたら放す。
# あわせて、Windows 側からの切断（シャットダウンなど）をエラー扱いしない上流の修正
# （FreeRDP PR #14168、3.34.0 で取り込み済み）を当てる。nixpkgs の freerdp が 3.34.0 以上になったら外す。
# 理由と外す条件は docs/architecture/windows-vm.md。
{ freerdp }:

freerdp.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [
    ./grab-once.patch
    ./disconnect-exit-code.patch
  ];
})
