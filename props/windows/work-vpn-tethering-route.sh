iface="${1:-}"
action="${2:-}"

case "$action" in
  up|dhcp4-change) ;;
  *) exit 0 ;;
esac

case "${CONNECTION_ID:-}" in
  tethering-*) ;;
  *) exit 0 ;;
esac

hosts_file="${WORK_VPN_HOSTS_FILE:-/etc/work-vpn-hosts}"
[ -r "$hosts_file" ] || exit 0

# ipv4.never-default yes のプロファイルでは IP4_GATEWAY が空になるため DHCP4_ROUTERS を優先する。
gw_list="${DHCP4_ROUTERS:-${IP4_GATEWAY:-}}"
gw="${gw_list%% *}"
[ -n "$iface" ] && [ -n "$gw" ] || exit 0

while IFS= read -r line || [ -n "$line" ]; do
  entry="${line%%#*}"
  entry="$(printf '%s' "$entry" | awk '{$1=$1; print}')"
  [ -n "$entry" ] || continue
  while IFS= read -r ip; do
    [ -n "$ip" ] || continue
    ip route replace "${ip}/32" via "$gw" dev "$iface"
  done < <((getent ahostsv4 "$entry" || true) | awk '{print $1}' | sort -u)
done < "$hosts_file"
