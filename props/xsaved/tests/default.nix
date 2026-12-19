# The xsaved scripts.
{
  pkgs,
  ...
}:
{
  xsaved-scripts =
    pkgs.runCommand "xsaved-scripts"
      {
        nativeBuildInputs = [
          pkgs.rsync
          pkgs.util-linux
        ];
      }
      ''
        bash ${./xsaved-scripts.sh} ${../publish.sh} ${../xsaved.sh}
        touch "$out"
      '';
}
