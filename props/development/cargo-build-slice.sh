adopt_build_processes() {
    local cgroup
    IFS= read -r cgroup 2>/dev/null </proc/self/cgroup || return 0
    [[ $cgroup != */build.slice/* ]] || return 0

    local runtime_dir=${XDG_RUNTIME_DIR:-/run/user/$UID}
    [[ -S $runtime_dir/bus ]] || return 0
    # PID 名前空間が異なると、同じ PID が user manager 側で別のプロセスを指すことがある。
    [[ $("$cargo_build_slice_readlink" /proc/self/ns/pid 2>/dev/null) == 'pid:[4026531836]' ]] || return 0

    local pids=("$$") parent_pid=$PPID parent_stat
    while (( parent_pid > 1 )) && [[ $(<"/proc/$parent_pid/comm") == *cargo* ]]; do
        IFS= read -r parent_stat < "/proc/$parent_pid/stat" || break
        pids+=("$parent_pid")
        IFS=' ' read -r _ parent_pid _ <<< "${parent_stat##*) }"
    done 2>/dev/null

    XDG_RUNTIME_DIR="$runtime_dir" "$cargo_build_slice_busctl" --user --timeout=2 --quiet call \
        org.freedesktop.systemd1 /org/freedesktop/systemd1 \
        org.freedesktop.systemd1.Manager StartTransientUnit 'ssa(sv)a(sa(sv))' \
        "cargo-$$.scope" fail 3 PIDs au "${#pids[@]}" "${pids[@]}" \
        Slice s build.slice CollectMode s inactive-or-failed 0 </dev/null >/dev/null 2>&1 || return 0

    # 呼び出しは移動の完了を待たずに返る。待たないと、すぐ次に起動した子が slice の外に残りうる。
    local tries
    for (( tries = 0; tries < 50; tries++ )); do
        IFS= read -r cgroup </proc/self/cgroup
        [[ $cgroup != */build.slice/* ]] || return 0
        "$cargo_build_slice_sleep" 0.01
    done
}

adopt_build_processes
exec "$@"
