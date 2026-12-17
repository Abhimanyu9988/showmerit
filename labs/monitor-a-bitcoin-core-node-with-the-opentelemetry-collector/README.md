# A Bitcoin Core node that is "up" but has stopped following the chain

Read the write-up: [Bitcoin Core Node 12 Blocks Behind and Still "Healthy": Catch It with the OpenTelemetry Collector](https://showmerit.com/abhimanyu/articles/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/)

A no-cloud lab: two Bitcoin Core 31.1 nodes on a private regtest chain, one Prometheus exporter per node
([jvstein/bitcoin-prometheus-exporter](https://github.com/jvstein/bitcoin-prometheus-exporter) v0.9.0) and one
OpenTelemetry Collector (contrib 0.165.0) scraping both every 5 s. No real bitcoin, nothing leaves your machine.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector
bash check.sh
```

Needs Docker and Python 3. Under 4 minutes on a GitHub runner. Results land in `evidence/local/`.
Optional: export `SPLUNK_ACCESS_TOKEN` and `SPLUNK_REALM` first and the Collector also sends the metrics to Splunk
Observability Cloud (not used for the published runs).

## Steps

1. **Healthy**: 10 test payments on network-node, then one new block; both nodes reach block 102.
2. **Fault**: `setnetworkactive false` on my-node; network-node adds a block every 5 s for 60 s; then the usual
   "is it up?" checks on my-node (container status, `getblockchaininfo`, `getconnectioncount`).
3. **Recovery**: `setnetworkactive true`; wait until my-node matches the network's height.

## Files

| File | What |
| --- | --- |
| `check.sh` | Checks for Docker and Python 3, then runs `run.sh` |
| `run.sh` | Starts the containers, runs the steps, saves the Collector's output, removes the containers |
| `analyze.py` | Reads only the Collector's `metrics.json`; writes `results.tsv` and `summary.txt`; fails if the fault or recovery is missing |
| `evidence/run1`, `evidence/run2` | Two runs on separate GitHub-hosted runners (workflow `lab-docker.yml`) |
