# The Quaderno planner, archive and transfer.
{
  pkgs,
  ...
}:
{
  quaderno = pkgs.runCommand "quaderno" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    cp ${../quaderno_plan.py} quaderno_plan.py
    cp ${../quaderno_archive.py} quaderno_archive.py
    cp ${../quaderno_transfer.py} quaderno_transfer.py
    cp ${./quaderno-plan.py} test_quaderno_plan.py
    cp ${./quaderno-archive.py} test_quaderno_archive.py
    cp ${./quaderno-transfer.py} test_quaderno_transfer.py
    python test_quaderno_plan.py
    python test_quaderno_archive.py
    python test_quaderno_transfer.py
    touch "$out"
  '';
}
