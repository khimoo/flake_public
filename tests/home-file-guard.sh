# home-file-guard の activation（$check）を、合成した旧世代・新世代の home-files と新しいホームで試す。
# ok/fails <ホームで実行するコマンド> [first]: first なら旧世代の無い初回として検査する。
mkdir -p old/files new/files
ln -s "$PWD/old/files" old/home-files
ln -s "$PWD/new/files" new/home-files
old="$PWD/old/files" new="$PWD/new/files"
n=0
case_() {
  n=$((n + 1))
  export HOME="$TMPDIR/home$n"
  mkdir -p "$HOME"
  (cd "$HOME" && bash -eu -c "$1") || exit 1
  (oldGenPath="$PWD/old"; newGenPath="$PWD/new"
   [ "$2" = first ] && unset oldGenPath
   . "$check") > "log$n" 2>&1
}
ok() { case_ "$1" "${2:-}" || { echo "case $n should pass: $1"; cat "log$n"; exit 1; }; }
fails() {
  if case_ "$1" "${2:-}"; then echo "case $n should stop: $1"; exit 1; fi
  grep -q home-file-guard: "log$n"
}
