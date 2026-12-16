---
title: 'Bitcoin Core Node 12 Blocks Behind and Still "Healthy": Catch It with the OpenTelemetry Collector'
description: 'Monitor a Bitcoin Core node with the OpenTelemetry Collector: on a test chain, a node 12 blocks behind looked healthy, but 0 peers showed in 3 to 5 s.'
date: '2026-12-04'
linkedin_date: '2026-12-04'
author: Abhimanyu Bajaj
tags:
- bitcoin
- opentelemetry
- observability
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/evidence
keep_share_image: true
laptop_text: Starts two Bitcoin Core nodes on a private test chain, two exporters and an OpenTelemetry Collector in Docker,
  runs every step and removes the containers. Free, needs Docker and Python 3, and took under 4 minutes on a GitHub runner.
  No cloud account, no real bitcoin.
linkedin: 'My Bitcoin node was running. Its RPC answered. It said it was 100% verified.

  It was also 12 blocks behind the network.


  I set up two Bitcoin Core 31.1 nodes on a private test chain and cut one off from its only peer for 60 seconds while
  the other kept adding blocks.


  What every "is it up?" check said:

  → container: running

  → RPC: answered, exit code 0

  → verification progress: 1.000000


  What the OpenTelemetry Collector saw, scraping every 5 seconds:

  → 0 peers, 3 to 5 seconds after the cut

  → the node stuck at block 102 while the network reached 114


  On the real Bitcoin network, 12 blocks is about 2 hours.


  One more surprise: after the network came back, catching up took 4 seconds in one run and 60 in the other.
  Bitcoin Core retries its saved peer on a 60-second timer.


  One command reruns it on your laptop, no cloud account and no real bitcoin:

  https://showmerit.com/abhimanyu/articles/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/


  What do you alert on for a node: process up, or keeping up?


  I work at Splunk, part of Cisco. Views are my own.


  #Bitcoin #OpenTelemetry #Observability #showmerit'
---

A Bitcoin node can be running, answering every RPC call and reporting itself fully verified while it has quietly
stopped following the chain. I cut one Bitcoin Core 31.1 node off from its only peer for 60 seconds while the rest of
my small test network added 12 blocks. The node stayed at block 102 while the network reached 114. Its container was
`running`, `getblockchaininfo` returned exit code 0, and `verificationprogress` read `1.000000` the whole time.

The OpenTelemetry Collector, scraping a Prometheus exporter every 5 seconds, recorded the node at 0 peers 3.0 s after
the cut in one run and 4.9 s in the other. It recorded it falling behind the network 8.0 s and 14.9 s after the cut.

**TL;DR**
- "Process up" and "RPC answers" stayed green for a node 12 blocks behind. So did Bitcoin Core's own verification progress.
- Peer count and "my height vs. the network's height" showed the problem within one or two scrapes.
- On the real network, which targets 2,016 blocks every two weeks ([about 10 minutes a block](https://developer.bitcoin.org/devguide/block_chain.html)), 12 blocks is roughly 2 hours of missed history.
- After the network came back, the node caught up in 4.3 s in one run and 59.9 s in the other: Bitcoin Core retries its `-addnode` peers every 60 seconds.

New to this? Here's a one-minute explainer first: **[What is a Bitcoin node? (YouTube Short)](https://youtube.com/shorts/rRce1hUo4eE)**.

## How the lab works

Everything runs in Docker on a private **regtest** chain, Bitcoin Core's local test mode: no real bitcoin, no
download of the real blockchain, nothing leaves the machine.

- **network-node** stands in for the rest of the Bitcoin network. It holds a test wallet and adds new blocks.
- **my-node** is the node you'd run and watch. Its only peer is network-node (`-addnode=network-node:18444`).
- One [bitcoin-prometheus-exporter](https://github.com/jvstein/bitcoin-prometheus-exporter) v0.9.0 per node turns
  Bitcoin Core's RPC answers into Prometheus metrics: `bitcoin_blocks`, `bitcoin_peers`, `bitcoin_mempool_size` and more.
- One OpenTelemetry Collector (contrib 0.165.0) scrapes both exporters every 5 s with its Prometheus receiver and writes
  every data point to a file.

[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/run.sh)
runs three steps:

1. **Healthy.** 10 test payments on network-node, then one new block. Both nodes reach block 102.
2. **The fault.** `setnetworkactive false` on my-node, the same thing a dropped connection or a firewall change does to
   a node. Network-node adds a block every 5 s for 60 s. Then it asks my-node the usual "is it up?" questions.
3. **Recovery.** `setnetworkactive true`, and it waits until my-node's height matches the network again.

Afterwards [`analyze.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/analyze.py)
reads only what the Collector wrote, not the nodes, and fails the run if the data doesn't show the fault and the
recovery. I ran it twice, on two separate GitHub-hosted runners (run 47379634468). Both passed.

## What the "is it up?" checks said

![run.log from run 1: during the fault my-node's container is running, getblockchaininfo exits 0 and verification progress is 1.000000 with 0 connections; below, what the Collector recorded](/abhimanyu/articles/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/run-log-fault.png)

Sixty seconds into the fault, in both runs:

| Check on my-node | What it said |
| --- | --- |
| Container status | `running` |
| `getblockchaininfo` | exit code 0, `blocks=102` |
| `initialblockdownload` | `False` (the node doesn't think it's syncing) |
| `verificationprogress` | `1.000000` |
| `getconnectioncount` | `0` |
| network-node's height | `114` |

`verificationprogress` measures how much of the chain the node *knows about* it has checked. A node that hears about no
new blocks has nothing left to check, so it reads 1.0. Of all those checks, only the connection count pointed at the problem.

## What the OpenTelemetry Collector recorded

![results.tsv from run 1, one row per my-node scrape: during the fault my-node stays at 102 blocks with 0 peers while the network climbs from 102 to 114; it catches up to 114 at 162 s](/abhimanyu/articles/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/results-table.png)

| | Run 1 | Run 2 |
| --- | --- | --- |
| Scrape interval | 5.0 s | 5.0 s |
| Healthy: 10 payments seen in my-node's mempool | 16.1 s after sending | 2.7 s after sending |
| Fault: my-node's height the whole 60 s | 102 | 102 |
| Fault: first data point with 0 peers | 3.0 s after the cut | 4.9 s after the cut |
| Fault: first data point behind the network | 8.0 s (1 block) | 14.9 s (2 blocks) |
| Fault: most blocks behind | 12 | 12 |
| Recovery: my-node's RPC caught up | 59.9 s | 4.3 s |
| Recovery: Collector saw it caught up with a peer back | 62.0 s | 8.9 s |

Peers dropped to 0 at the first or second scrape after the cut. "Blocks behind" needs a new block to happen first, so it
showed up a little later, and kept growing by one block every 5 s.

### Why recovery took 4 seconds once and 60 seconds the other time

When the network came back, my-node didn't reconnect straight away in run 1. Bitcoin Core's thread for `-addnode` peers
sleeps 60 seconds after a pass in which it tried a connection, and 2 seconds otherwise
([`ThreadOpenAddedConnections` in net.cpp](https://github.com/bitcoin/bitcoin/blob/master/src/net.cpp)). So, depending on
where that timer was, catching up took anywhere from a few seconds to a full minute. Your alert should give a node
about a minute to reconnect before it pages someone.

## What to watch on a Bitcoin node

- **Peer count.** `bitcoin_peers` at 0 caught the problem first in both runs. A healthy mainnet node normally has many
  peers; alert when it drops to 0 or far below its usual count.
- **Height vs. a reference.** Compare `bitcoin_blocks` with a second node you trust, the way this lab compares my-node
  with network-node. Alert when it's 2 or more blocks behind for more than a few minutes.
- **Time since the last new block.** With a single node, track how long `bitcoin_blocks` hasn't changed. Bitcoin blocks
  arrive about every 10 minutes on average ([difficulty target](https://developer.bitcoin.org/devguide/block_chain.html)), with real variation, so allow well over that before alerting.
- **Not on its own:** process up, RPC answering, or `verificationprogress`. All three looked healthy here for a node 12 blocks behind.

## How do I know if my Bitcoin Core node is behind?

Compare its block height with a second node you trust, and watch its peer count. In this lab the node stayed at block 102 while the network reached 114. The OpenTelemetry Collector recorded 0 peers 3.0 and 4.9 seconds after the cut.

## Why is verificationprogress 1.0 when my node is behind?

It measures how much of the chain the node knows about it has checked. A node cut off from its only peer hears about no new blocks, so it read 1.000000 here while it was 12 blocks behind.

## How long does a Bitcoin Core node take to catch up after its connection comes back?

In this lab, 4.3 seconds in one run and 59.9 seconds in the other, with 12 blocks to fetch. Bitcoin Core waits up to 60 seconds before it tries an `-addnode` peer again.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector
bash check.sh
```

Needs Docker and Python 3. Your results land in `evidence/local/`: `run.log`, `results.tsv`, `summary.txt` and the
Collector's raw `metrics.json`.

`run.sh` can also send the same metrics to Splunk Observability Cloud: set `SPLUNK_ACCESS_TOKEN` and `SPLUNK_REALM`
before running it, and it adds the Collector's SignalFx exporter. The two runs above didn't use that path.

## What I didn't test

- Bitcoin mainnet or testnet: only a private regtest chain, with two nodes and blocks every 5 s.
- A node with many peers losing some of them: my-node had exactly one peer.
- Other failure modes, such as a stuck disk, a corrupted database or the node's process crashing.
- Sending the data to Splunk Observability Cloud, or any detector or alert: the numbers here come from the Collector's own file output.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/run.sh)
- [`analyze.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/analyze.py)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/monitor-a-bitcoin-core-node-with-the-opentelemetry-collector/evidence): the raw output of both runs

## Sources

- [Bitcoin block chain: difficulty targets 2,016 blocks per two weeks, about 10 minutes a block (developer.bitcoin.org)](https://developer.bitcoin.org/devguide/block_chain.html)
- [Bitcoin Core `net.cpp`: `ThreadOpenAddedConnections`](https://github.com/bitcoin/bitcoin/blob/master/src/net.cpp)
- [jvstein/bitcoin-prometheus-exporter](https://github.com/jvstein/bitcoin-prometheus-exporter)
- [bitcoin/bitcoin Docker images](https://hub.docker.com/r/bitcoin/bitcoin)
- [OpenTelemetry Collector Prometheus receiver](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/main/receiver/prometheusreceiver)

---
_I reproduced this on two GitHub-hosted runners. The lab code and raw output are in the repo. Drafted with AI assistance and reviewed by me._
