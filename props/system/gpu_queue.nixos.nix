# 列はユーザーごとに別で、ほかのユーザーのタスクを待たない。1 台の GPU を 2 人で使うと計算が重なるので、1 人までにする。
# gpu_queue(m, u) が nixos.local.gpuQueue.owner(m) = u を要求し、2 人が選ぶと purposes の等式衝突で止まる。
{ lib, ... }:
{
  options.local.gpuQueue.owner = lib.mkOption {
    type = lib.types.str;
    description = "このホストの GPU を使うアカウント名";
  };
}
