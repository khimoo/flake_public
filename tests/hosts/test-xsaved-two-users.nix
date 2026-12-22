{ ... }:
{
  # Web UI の名前は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人まで（purposes の等式衝突で止める）。
  users.users = {
    alice = {
      isNormalUser = true;
    };
    bob = {
      isNormalUser = true;
    };
  };
}