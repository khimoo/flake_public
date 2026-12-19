{ user, ... }:
{
  test.words = [ "own:${user.name}" ];
}
