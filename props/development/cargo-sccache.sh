out_dir_hash() {
    local entries digest
    entries=$("$out_dir_find" . ! -type d \( -type f -name '*.rs' -printf f -o -printf x -quit \)) || return 1
    [[ $entries == f* && $entries != *x ]] || return 1

    digest=$(
        LC_ALL=C "$out_dir_tar" --sort=name --format=gnu --mtime=@0 --numeric-owner \
            --owner=0 --group=0 --mode=0644 --hard-dereference -cf - . |
            "$out_dir_sha256sum"
    ) || return 1
    printf '%s\n' "${digest%% *}"
}

share_out_dir() (
    set -o pipefail
    local cache_root=${XDG_CACHE_HOME:-$HOME/.cache}/cargo-out-dir
    local hash destination staging
    [[ $cache_root == /* ]] || cache_root=$PWD/$cache_root
    cd -- "$OUT_DIR" > /dev/null || return 1
    hash=$(out_dir_hash) || return 1
    destination=$cache_root/$hash

    if [[ ! -d $destination ]]; then
        "$out_dir_mkdir" -p -- "$cache_root" || return 1
        staging=$("$out_dir_mktemp" -d -- "$cache_root/.tmp.XXXXXX") || return 1
        trap '"$out_dir_rm" -rf -- "$staging"' EXIT
        "$out_dir_cp" -R -- . "$staging" || return 1
        cd -- "$staging" || return 1
        [[ $(out_dir_hash) == "$hash" ]] || return 1
        # cargo は、依存クレートの記録より新しいソースを変更とみなして再コンパイルする。
        "$out_dir_find" . -type f -exec "$out_dir_touch" -d @1 -- {} + || return 1
        "$out_dir_mv" -T --update=none -- "$staging" "$destination" || return 1
        [[ -d $destination ]] || return 1
    fi

    printf '%s\n' "$destination"
)

crate_types=()
incremental=
external=
previous=
for arg in "${@:2}"; do
    case $previous in
        --crate-type) crate_types+=("$arg") ;;
        -C|--codegen) [[ $arg != incremental=* && $arg != incremental ]] || incremental=1 ;;
    esac
    case $arg in
        --cap-lints|--cap-lints=*) external=1 ;;
        --crate-type=*) crate_types+=("${arg#*=}") ;;
        -Cincremental|-Cincremental=*|--codegen=incremental|--codegen=incremental=*) incremental=1 ;;
    esac
    previous=$arg
done

if [[ ${#crate_types[@]} == 1 && ${crate_types[0]} == proc-macro && -n ${out-} && -v NIX_LDFLAGS ]]; then
    rpath=" -rpath $out/lib "
    flags=" $NIX_LDFLAGS "
    while [[ $flags == *"$rpath"* ]]; do
        flags=${flags/"$rpath"/" "}
    done
    flags=${flags# }
    export NIX_LDFLAGS=${flags% }
fi

[[ ${1##*/} == rustc ]] || exec "$@"
# cargo が --cap-lints を付けるのは、パス以外から取得したクレートだけ。手元のクレートでは、proc-macro が読むファイルの変更が sccache の鍵に入らない。
[[ -n $external ]] || exec "$@"
[[ ${#crate_types[@]} == 1 && ${crate_types[0]} =~ ^(lib|rlib)$ && -z $incremental ]] || exec "$@"
# nixpkgs の rustc ラッパーが NIX_RUSTFLAGS から足す引数は、sccache の鍵に入らない。
[[ -z ${NIX_RUSTFLAGS-} ]] || exec "$@"
set_sccache_socket && [[ -S $sccache_socket ]] || exec "$@"

if [[ -n ${OUT_DIR-} ]] && shared_out_dir=$(share_out_dir 2>/dev/null); then
    export OUT_DIR=$shared_out_dir
fi

unset CARGO_CACHE_RUSTC_INFO CARGO_INCREMENTAL CARGO_BUILD_INCREMENTAL
export SCCACHE_SERVER_UDS=$sccache_socket SCCACHE_IGNORE_SERVER_IO_ERROR=1
exec "$sccache_exe" "$@"
