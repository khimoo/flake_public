usage() {
  cat >&2 <<'U'
usage: stem-fission [--quality medium|high|highest] [--stems A,B,...] [--output-dir DIR] SONG...
  曲を vocals、drums、bass、other に分け、DIR/<曲名>/<ステム>.wav に書く（既定は medium、全ステム、./separated）。
U
  exit 2
}

quality=medium stems=vocals,drums,bass,other out=separated songs=()
while [ $# -gt 0 ]; do
  case $1 in
    --quality) quality=${2:?}; shift 2 ;;
    --stems) stems=${2:?}; shift 2 ;;
    --output-dir) out=${2:?}; shift 2 ;;
    --) shift; songs+=("$@"); break ;;
    -*) usage ;;
    *) songs+=("$1"); shift ;;
  esac
done
[ ${#songs[@]} -gt 0 ] || usage
case $quality in medium | high | highest) ;; *) usage ;; esac
IFS=, read -ra names <<<"$stems"
for stem in "${names[@]}"; do
  case $stem in vocals | drums | bass | other) ;; *) usage ;; esac
done

title() {
  local name
  name=$(basename -- "$1")
  printf '%s' "${name%.*}"
}

# 長い計算を始める前に、すべての曲を確かめる。
declare -A seen=()
for song in "${songs[@]}"; do
  name=$(title "$song")
  if [ ! -f "$song" ]; then
    echo "stem-fission: ファイルがない: $song" >&2
    exit 1
  fi
  if [ -n "${seen[$name]:-}" ]; then
    echo "stem-fission: 保存先が同じになる曲がある: ${seen[$name]} と $song" >&2
    exit 1
  fi
  seen[$name]=$song
  for stem in "${names[@]}"; do
    if [ -e "$out/$name/$stem.wav" ]; then
      echo "stem-fission: すでにある: $out/$name/$stem.wav" >&2
      exit 1
    fi
  done
done

mimikopi-env stem-fission-core install
mkdir -p -- "$out"
out=$(realpath -- "$out")
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
for song in "${songs[@]}"; do
  name=$(title "$song")
  channels=$(ffprobe -v error -select_streams a:0 -show_entries stream=channels -of csv=p=0 "file:$song" | head -n 1)
  if [ -z "$channels" ]; then
    echo "stem-fission: 音声がない: $song" >&2
    exit 1
  fi
  # モデルはモノラルとステレオだけを受け付ける。
  downmix=()
  [ "${channels%%,*}" -le 2 ] || downmix=(-ac 2)
  ffmpeg -nostdin -v error -y -i "file:$song" -map 0:a:0 "${downmix[@]}" -c:a pcm_f32le "$work/song.wav"
  # 一曲ごとに並び直し、ほかの GPU の処理を間に入れる。
  mimikopi-gpu stem-fission-core separate --quality "$quality" --stems "$stems" --out-dir "$out/$name" "$work/song.wav"
  printf '%s\n' "${names[@]/#/"$out/$name/"}" | sed 's/$/.wav/'
done
