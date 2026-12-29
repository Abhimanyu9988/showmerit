# Low-level Splunk Observability Cloud reads used by lib.sh, from the proven Prometheus lab: SignalFlow over a past window, and the series API.
# Sourced, never run alone. Needs SPLUNK_REALM and SPLUNK_API_TOKEN.
API="https://api.${SPLUNK_REALM}.signalfx.com"
STREAM="https://stream.${SPLUNK_REALM}.signalfx.com"
series() { curl -sS --max-time 20 -G -H "X-SF-Token: $SPLUNK_API_TOKEN" "$API/v2/metrictimeseries" --data-urlencode "query=$1" --data-urlencode "limit=1000" 2>/dev/null; }

# SignalFlow answers as a stream of events. This prints one value per point between start and stop, summed across series.
signalflow() {   # program, start ms, stop ms, resolution ms
  curl -sS --max-time 60 -X POST -H "X-SF-Token: $SPLUNK_API_TOKEN" -H "Content-Type: text/plain" --data-binary "$1" \
    "$STREAM/v2/signalflow/execute?start=$2&stop=$3&resolution=${4:-10000}&immediate=true" 2>/dev/null |
    awk '/^event:/ { if (b != "") print e "\t" b; e = $2; b = ""; next }
         /^data:/  { sub(/^data: ?/, ""); b = b $0; next }
         END       { if (b != "") print e "\t" b }' |
    jq -Rr --argjson from "$2" --argjson to "$3" 'split("\t") | select(.[0] == "data") | (.[1] | fromjson? // {})
      | select(.logicalTimestampMs >= $from and .logicalTimestampMs < $to) | select((.data // []) | length > 0)
      | "\(.logicalTimestampMs) \([.data[]?.value // empty] | add // 0)"' 2>/dev/null
}

# This lab's two reads (fix.sh).
sf_points() {   # node name, from (epoch s): "<points> <10 s slots with data> <seconds from 'from' to the first point, or null>"
  local out try
  for try in 1 2 3; do
    out=$(signalflow "data('cpu.utilization', filter=filter('k8s.cluster.name', '$LAB_NAME') and filter('k8s.node.name', '$1'), rollup='count').sum().publish()" "$(( $2 * 1000 ))" "$(( ($2 + 120) * 1000 ))")
    [ -n "$out" ] && break; sleep 10
  done
  echo "$out" | awk -v from="$2" 'NF >= 2 {s += $2; n++; if (f == "" || $1 < f) f = $1} END {printf "%.0f %d %s", s, n, (f == "" ? "null" : int(f / 1000 - from))}'
}
host_props() {   # node name: the host dimension's kernel and OS properties in Splunk Observability Cloud, as the agent sent them
  local k got
  for k in host host.name; do
    got=$(curl -sS --max-time 20 -H "X-SF-Token: $SPLUNK_API_TOKEN" "$API/v2/dimension/$k/$1" 2>/dev/null |
      jq -c '(.customProperties // {}) | with_entries(select(.key | test("kernel|os_|linux")))' 2>/dev/null)
    [ -n "$got" ] && [ "$got" != "{}" ] && { echo "$k=$1 $got"; return 0; }
  done
  echo "none found for host or host.name=$1"
}
