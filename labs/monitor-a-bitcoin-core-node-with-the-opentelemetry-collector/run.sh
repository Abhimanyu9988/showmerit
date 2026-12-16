#!/usr/bin/env bash
# A Bitcoin Core node that is "up" but has stopped following the chain, and what the OpenTelemetry Collector sees.
#
# Two Bitcoin Core 31.1 nodes on a private regtest chain (no real bitcoin, no sync, nothing leaves your machine):
#   network-node  stands in for the rest of the Bitcoin network: it holds the wallet and adds new blocks
#   my-node       the node you run and watch; its only peer is network-node
# One Prometheus exporter per node, one OpenTelemetry Collector (contrib 0.165.0) scraping both every 5 s.
# The Collector writes every data point to a file, and to Splunk Observability Cloud too if SPLUNK_ACCESS_TOKEN and
# SPLUNK_REALM are set.
#
# Steps: healthy (blocks and transactions flow), cut my-node off the network for 60 s while 12 new blocks arrive,
# reconnect. Afterwards it reads the Collector's own output and writes evidence/ (run.log, results.tsv, summary.txt).
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
mkdir -p "$OUT" c/conf c/out
chmod 777 c/out
rm -f c/out/*.json
exec > >(tee "$OUT/run.log") 2>&1

BITCOIN=bitcoin/bitcoin:31.1
EXPORTER=jvstein/bitcoin-prometheus-exporter:v0.9.0
COLLECTOR=otel/opentelemetry-collector-contrib:0.165.0
NET=btc-lab
RPC="-regtest -rpcuser=lab -rpcpassword=lab"

cli() { local n=$1; shift; docker exec "$n" bitcoin-cli $RPC "$@"; }
now() { date -u +%s.%N | cut -c1-14; }
mark() { echo "$1 $(now)" >> c/marks.txt; echo "   [$1 at $(date -u +%T)]"; }
cleanup() { docker rm -f collector exporter-my exporter-net my-node network-node >/dev/null 2>&1; docker network rm "$NET" >/dev/null 2>&1; true; }

# ---- Collector config: file always, Splunk Observability Cloud only when a token is set -----------------------------
EXPORTERS="[file]"
SPLUNK_BLOCK=""
if [ -n "${SPLUNK_ACCESS_TOKEN:-}" ] && [ -n "${SPLUNK_REALM:-}" ]; then
  EXPORTERS="[file, signalfx]"
  SPLUNK_BLOCK="  signalfx:
    access_token: \${env:SPLUNK_ACCESS_TOKEN}
    realm: \${env:SPLUNK_REALM}"
fi
cat > c/conf/collector.yaml <<YAML
receivers:
  prometheus:
    config:
      scrape_configs:
        - job_name: my-node
          scrape_interval: 5s
          static_configs:
            - targets: ["exporter-my:9332"]
        - job_name: network-node
          scrape_interval: 5s
          static_configs:
            - targets: ["exporter-net:9332"]
processors:
  resource:
    attributes:
      - key: deployment.environment
        value: bitcoin-lab
        action: upsert
exporters:
  file:
    path: /out/metrics.json
$SPLUNK_BLOCK
service:
  pipelines:
    metrics:
      receivers: [prometheus]
      processors: [resource]
      exporters: $EXPORTERS
YAML

echo "== versions"
echo "   bitcoin: $BITCOIN | exporter: $EXPORTER | collector: $COLLECTOR"
echo "   splunk export: $([ "$EXPORTERS" = "[file]" ] && echo off || echo "on (realm $SPLUNK_REALM)")"
echo "   started $(date -u +%FT%TZ)"

cleanup
: > c/marks.txt
docker network create "$NET" >/dev/null
for img in "$BITCOIN" "$EXPORTER" "$COLLECTOR"; do docker pull -q "$img" >/dev/null || { echo "CHECK FAILED: can't pull $img"; exit 1; }; done

NODE_ARGS="-regtest=1 -printtoconsole=1 -server=1 -rpcuser=lab -rpcpassword=lab -rpcbind=0.0.0.0 -rpcallowip=0.0.0.0/0 -fallbackfee=0.0002"
docker run -d --name network-node --network "$NET" "$BITCOIN" $NODE_ARGS >/dev/null
docker run -d --name my-node --network "$NET" "$BITCOIN" $NODE_ARGS -addnode=network-node:18444 >/dev/null
for n in network-node my-node; do
  for _ in $(seq 1 60); do cli "$n" getblockcount >/dev/null 2>&1 && break; sleep 1; done
  cli "$n" getblockcount >/dev/null 2>&1 || { docker logs "$n" 2>&1 | tail -30; echo "CHECK FAILED: $n RPC never answered"; cleanup; exit 1; }
  echo "   $n: Bitcoin Core $(cli "$n" getnetworkinfo | python3 -c 'import json,sys; print(json.load(sys.stdin)["subversion"])')"
done

for pair in "exporter-my my-node" "exporter-net network-node"; do
  set -- $pair
  docker run -d --name "$1" --network "$NET" -e BITCOIN_RPC_HOST="$2" -e BITCOIN_RPC_PORT=18443 \
    -e BITCOIN_RPC_USER=lab -e BITCOIN_RPC_PASSWORD=lab -e SMARTFEE_BLOCKS=2 -e HASHPS_BLOCKS=120 "$EXPORTER" >/dev/null
done
docker run -d --name collector --network "$NET" -v "$PWD/c/conf:/conf:ro" -v "$PWD/c/out:/out" \
  -e SPLUNK_ACCESS_TOKEN="${SPLUNK_ACCESS_TOKEN:-}" -e SPLUNK_REALM="${SPLUNK_REALM:-}" "$COLLECTOR" --config=/conf/collector.yaml >/dev/null

height() { cli "$1" getblockcount 2>/dev/null || echo "?"; }
peers() { cli "$1" getconnectioncount 2>/dev/null || echo "?"; }
mempool() { cli "$1" getmempoolinfo 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["size"])' 2>/dev/null || echo "?"; }
state() { echo "my-node height $(height my-node), peers $(peers my-node), mempool $(mempool my-node) | network-node height $(height network-node), mempool $(mempool network-node)"; }
wait_for() {  # seconds, description, test command...
  local secs=$1 what=$2; shift 2
  for _ in $(seq 1 "$secs"); do "$@" && return 0; sleep 1; done
  echo "   WARN: $what not reached in ${secs}s"; return 1
}

echo
echo "== SETUP: a wallet on network-node and 101 starting blocks (the first block reward needs 100 more to be spendable)"
cli network-node createwallet lab >/dev/null
ADDR=$(cli network-node -rpcwallet=lab getnewaddress)
cli network-node generatetoaddress 101 "$ADDR" >/dev/null
wait_for 60 "my-node at 101" sh -c '[ "$(docker exec my-node bitcoin-cli '"$RPC"' getblockcount)" = 101 ]'
echo "   $(state)"

echo
echo "== STEP 1 (healthy): 10 payments on network-node, then one new block"
sleep 20   # let the Collector record the healthy baseline
mark healthy_start
for i in $(seq 1 10); do cli network-node -rpcwallet=lab sendtoaddress "$(cli network-node -rpcwallet=lab getnewaddress)" 0.1 >/dev/null; done
mark payments_sent
wait_for 90 "10 payments in my-node's mempool" sh -c '[ "$(docker exec my-node bitcoin-cli '"$RPC"' getmempoolinfo | python3 -c "import json,sys; print(json.load(sys.stdin)[\"size\"])")" = 10 ]' && mark payments_seen_by_my_node
echo "   $(state)"
sleep 10
cli network-node generatetoaddress 1 "$ADDR" >/dev/null
mark block_102_added
wait_for 30 "my-node at 102" sh -c '[ "$(docker exec my-node bitcoin-cli '"$RPC"' getblockcount)" = 102 ]' && mark block_102_seen_by_my_node
echo "   $(state)"
sleep 15

echo
echo "== STEP 2 (the fault): my-node loses its network for 60 s while the network adds 12 blocks"
cli my-node setnetworkactive false >/dev/null
mark fault_start
for i in $(seq 1 12); do
  sleep 5
  cli network-node generatetoaddress 1 "$ADDR" >/dev/null
done
echo "   $(state)"
echo "   what an 'is it up?' check sees on my-node, 60 s into the fault:"
echo "     container status: $(docker inspect -f '{{.State.Status}}' my-node)"
cli my-node getblockchaininfo > c/chaininfo-fault.json; echo "     getblockchaininfo exit code: $?"
python3 - c/chaininfo-fault.json <<'PY' | sed 's/^/     /'
import json, sys
d = json.load(open(sys.argv[1]))
print(f"blocks={d['blocks']} initialblockdownload={d['initialblockdownload']} verificationprogress={d['verificationprogress']:.6f}")
PY
echo "     getconnectioncount: $(peers my-node)"
sleep 12   # two Collector reads (every 5 s), so block 12 is always recorded before the network comes back

echo
echo "== STEP 3 (recovery): my-node's network comes back"
cli my-node setnetworkactive true >/dev/null
mark recovery_start
NETH=$(height network-node)
wait_for 120 "my-node caught up to $NETH" sh -c '[ "$(docker exec my-node bitcoin-cli '"$RPC"' getblockcount)" = "'"$NETH"'" ]' && mark caught_up_by_rpc
echo "   $(state)"
sleep 25   # the Collector records the recovered state
mark end
docker logs exporter-my > "$OUT/exporter-my.log" 2>&1
docker logs collector > "$OUT/collector.log" 2>&1
docker stop -t 10 collector >/dev/null   # flush the file exporter
cp c/out/metrics.json "$OUT/metrics.json"
cp c/marks.txt "$OUT/marks.txt"
cleanup

echo
echo "== WHAT THE COLLECTOR RECORDED"
python3 analyze.py "$OUT"
rc=$?
echo
echo "== done $(date -u +%FT%TZ)"
exit $rc
