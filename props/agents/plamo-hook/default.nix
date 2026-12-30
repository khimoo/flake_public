# Claude が書いた文を PLaMo で訳す Claude Code のフック。どのイベントを受け取るかは reply-hook が決める。
{
  writeShellApplication,
  python3,
  plamo-translate,
}:
writeShellApplication {
  name = "plamo-hook";
  text = ''
    PYTHONPATH=${plamo-translate.library}/lib:${../reply-hook/shared} exec ${python3.interpreter} -B ${./.}/hook.py
  '';
}
