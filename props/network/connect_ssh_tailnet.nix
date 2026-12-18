{
  writes =
    { connect_ssh }:
    [
      {
        target = "connect_ssh";
        value = true;
      }
    ];
}
