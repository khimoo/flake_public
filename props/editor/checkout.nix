{
  public =
    { user }:
    {
      root = (user.home + "/") + (user.flake_root or "sagyo/flake_public");
    };
}
