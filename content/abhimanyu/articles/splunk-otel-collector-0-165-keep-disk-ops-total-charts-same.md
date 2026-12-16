---
title: 'Splunk OTel Collector 0.165: Keep disk_ops.total Charts, Same Numbers'
description: 'disk_ops.total gone after Splunk OTel Collector 0.165? system.disk.operations gave the same count in 3 of 3 runs on 0.164: 75,640 and 75,640 in the first.'
date: '2026-12-02'
linkedin_date: '2026-12-02'
author: Abhimanyu Bajaj
tags:
- opentelemetry
- splunk
- observability
- kubernetes
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/evidence
region: eu-central-1
keep_share_image: true
laptop_check: false
linkedin: 'My disk chart moved to a new metric.

  Old: 75,640 operations. New: 75,640.


  Splunk OTel Collector 0.165 reports disk activity as the OpenTelemetry-native system.disk.operations, and its release note
  gives a SignalFlow query for charts built on disk_ops.total.


  I ran 0.164.0 and 0.165.1 on one EKS node: 40 s of direct 4 KiB writes, three runs each, read back from Splunk next to the
  kernel''s /proc/diskstats.


  What I saw:

  → The query matched disk_ops.total to the operation in all three 0.164.0 runs: 75,640, 72,268 and 84,148.

  → It adds up every device, and the disk''s partitions are devices too: the disk itself did 37,559 in the first run.

  → With 0.165.1, no disk_ops.total arrived, and the query carried on through the upgrade.


  Two queries for two questions.

  Same scale as your old chart:

  data(''system.disk.operations'', rollup=''delta'').sum(by=[''host.name''])

  One disk on its own: add filter(''device'', ''nvme0n1''). It read within 0.7% of the kernel in five of six runs and about
  half the old values, so rescale thresholds if you switch to it.


  What I took away:

  → You can move charts before the upgrade. The query already works on 0.164.

  → Check your series list for partitions.


  I reproduced it in a throwaway AWS account. The post has every step:

  https://showmerit.com/abhimanyu/articles/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/


  Do your disk charts count partitions too?


  I work at Splunk, part of Cisco. Views are my own.


  #OpenTelemetry #Splunk #Observability #showmerit'
---

Moving a `disk_ops.total` chart to the Splunk OTel Collector's `system.disk.operations` kept its numbers exactly: the release note's SignalFlow query matched `disk_ops.total` to the operation in all three 0.164.0 windows where both were sent (75,640, 72,268 and 84,148), and it carried straight on after the upgrade to 0.165.1. So you can move charts before you upgrade.

The query adds up every device, and the disk's partitions are devices too: in the first run the kernel counted 37,559 operations on `nvme0n1` and exactly twice that, 75,118, across every device line. Adding `filter('device', 'nvme0n1')` gave the disk's own count, within 0.7% of the kernel in five of six runs. On this node (one NVMe disk, the writes on one of its partitions) the filtered query read about half the old values, so if you switch a chart to the filtered query, rescale its thresholds; the unfiltered query needs no change.

**TL;DR**
- Same scale as `disk_ops.total`: `data('system.disk.operations', rollup='delta').sum(by=['host.name'])`.
- One disk on its own: the same query with `filter('device', 'nvme0n1')`, about half of that here, so rescale thresholds only if you switch to it.

New to this? Here's a one-minute explainer first: **[What is a disk partition? (YouTube Short)](https://youtube.com/shorts/sKqqwLCm4f0)**.

## How I compared the two versions

`system.disk.operations` has one series per device and direction (the list Splunk returned is below). Splunk OTel Collector 0.164.0 also sent `disk_ops.total`; 0.165 no longer sends it by default.

On EKS 1.34 with two t3.large nodes, I installed the Splunk OTel Collector chart 0.164.0 (agent 0.164.0), ran three runs, then ran `helm upgrade` on the same release to chart 0.165.0 (agent 0.165.1) and ran three more. One values file served both, pinning host metrics to 10 s, because chart 0.165.0 alone collects every minute by default. The chart version was the only change.

Each run, on one node: a pod read `/proc/diskstats` (the kernel's per-device table), waited 20 s, wrote 4 KiB blocks with `O_DIRECT` for 40 s, waited 30 s and read it again. Then I read Splunk for that node over exactly that 90 s window.

## Six runs side by side: 75,640 on the query, 37,559 on the disk

The first 0.164 run, as the lab printed it:

```text
node A /proc/diskstats reads+writes: 75118 on every device line, 37559 on non-partition devices, 37559 on nvme0n1 alone; ...
disk_ops.total: 9 points over 1 series, sum 75640
system.disk.operations delta .sum(by=['host.name']): 9 points over 8 series (device x direction), sum 75640; device nvme0n1 only: 37820
```

All six runs, in operations over each run's window:

| Run | Agent | `disk_ops.total` | Release note's query | Kernel, every device line | Query, `nvme0n1` only | Kernel, `nvme0n1` | dd writes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| v164-1 | 0.164.0 | 75,640 | 75,640 | 75,118 | 37,820 | 37,559 | 37,376 |
| v164-2 | 0.164.0 | 72,268 | 72,268 | 71,754 | 36,134 | 35,877 | 35,840 |
| v164-3 | 0.164.0 | 84,148 | 84,148 | 83,622 | 42,074 | 41,811 | 41,728 |
| v165-1 | 0.165.1 | no points | 88,122 | 84,232 | 44,061 | 42,116 | 41,984 |
| v165-2 | 0.165.1 | no points | 81,498 | 80,972 | 40,749 | 40,486 | 40,448 |
| v165-3 | 0.165.1 | no points | 83,034 | 82,512 | 41,517 | 41,256 | 41,216 |

With 0.165.1, Splunk held no `disk_ops.total` point for the node in any of the three windows, and the query carried straight on through the upgrade. The first window after the rollout, v165-1, read 4.6% above the kernel on `nvme0n1`, against 0.6% to 0.7% in the other five runs.

![Splunk chart for node A across all six runs: disk_ops.total (grey columns) sits under the release note's query (orange line) on 0.164.0, then only the query arrives on 0.165.1](/abhimanyu/articles/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/splunk-chart.png)

## Partitions are devices too

At the end, the lab listed the node's `system.disk.operations` series as Splunk holds them:

```text
node A system.disk.operations series in Splunk (device/direction): nvme0n1/read nvme0n1/write nvme0n1p1/read nvme0n1p1/write nvme0n1p127/read nvme0n1p127/write nvme0n1p128/read nvme0n1p128/write
```

The disk `nvme0n1` and its partitions `nvme0n1p1`, `nvme0n1p127` and `nvme0n1p128` each have their own series, and the query adds them all up. The kernel's table shows what that does: in every run, the count over every device line is exactly twice the count on `nvme0n1` alone (75,118 and 37,559 in the first), so each write was counted on the disk and again on one of its partitions. `disk_ops.total` gave the same sum, which is why a chart keeps its scale when it moves to the query.

## Two queries for two questions

As the lab ran them, for one node:

```text
data('system.disk.operations', filter=filter('k8s.cluster.name', '<cluster>') and filter('k8s.node.name', '<node>'), rollup='delta').sum(by=['host.name'])
data('system.disk.operations', filter=filter('k8s.cluster.name', '<cluster>') and filter('k8s.node.name', '<node>') and filter('device', 'nvme0n1'), rollup='delta').sum(by=['host.name'])
```

The one-disk query read 0.6% to 0.7% above the kernel in five runs, 257 to 263 operations each time. A likely cause is the 256 test writes the lab makes just before each window opens, which the first 10 s point can include; I didn't isolate it. For v165-1, the lab didn't record what ran on the node just before that window, right after the upgrade.

Device names depend on the instance, so check your series list first.

## Keep 10 s points through the upgrade

Chart 0.165.0 collects host metrics every minute by default. If your charts expect 10 s points, this is the setting from the lab's [values.yaml](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/values.yaml), the same file for both charts; the agents' rendered ConfigMaps read 10s with each:

```yaml
agent:
  config:
    receivers:
      host_metrics:
        collection_interval: 10s
```

## What replaces disk_ops.total after the 0.165 upgrade?

The OpenTelemetry metric `system.disk.operations`, summed by host: `data('system.disk.operations', rollup='delta').sum(by=['host.name'])`. On 0.164.0, where both metrics arrive, it gave the same count as `disk_ops.total` in all three runs.

## Can I move my disk charts before I upgrade?

Yes. Splunk OTel Collector 0.164.0 already sent `system.disk.operations` in this lab, so the new query worked before the upgrade and carried on after it, on 0.165.1.

## Why is system.disk.operations about twice what my disk did?

It counts the disk and each of its partitions, and the query adds them all up. In the first run the kernel counted 37,559 operations on `nvme0n1` and 75,118 across every device line. Add `filter('device', 'nvme0n1')`, with your own disk's name, to chart one disk.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same
export SPLUNK_REALM=us1 SPLUNK_ACCESS_TOKEN=... SPLUNK_API_TOKEN=...
export LAB_NAME=disk-lab AWS_REGION=eu-central-1
terraform init && terraform apply -var lab_name=disk-lab
./reproduce.sh   # chart 0.164.0: three runs
./fix.sh         # helm upgrade to chart 0.165.0: three runs, then all six side by side
./cleanup.sh && terraform destroy -var lab_name=disk-lab
```

The raw output of my run is in the lab's evidence folder.

## What I didn't test

- `disk_ops.pending` and `system.disk.pending_operations`: this lab measured operations only.
- Detectors: I read the sums a chart would show, not how an alert behaves.
- Other disk layouts: one EKS node, one partitioned disk, one write pattern.

## Every file in this lab

Everything above runs from these files. Open any of them to copy it, or clone the repo as shown:

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/check.sh)
- [`cleanup.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/cleanup.sh)
- [`clock.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/clock.sh)
- [`fix.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/fix.sh)
- [`k8s/10-io.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/k8s/10-io.yaml)
- [`lib.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/lib.sh)
- [`main.tf`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/main.tf)
- [`providers.tf`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/providers.tf)
- [`reproduce.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/reproduce.sh)
- [`splunk.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/splunk.sh)
- [`values.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/values.yaml)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/splunk-otel-collector-0-165-keep-disk-ops-total-charts-same/evidence): the raw output of my run

## Sources

- [Splunk OTel Collector CHANGELOG](https://github.com/signalfx/splunk-otel-collector/blob/main/CHANGELOG.md)
- [Splunk OTel Collector chart CHANGELOG](https://github.com/signalfx/splunk-otel-collector-chart/blob/main/CHANGELOG.md)
- [signalfx exporter: stop producing disk_ops metrics by default (contrib PR 52729)](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52729)

Disclosure: I work at Splunk, part of Cisco. This is my personal blog; the post isn't sponsored or reviewed by my employer.

---
_I reproduced this in a disposable AWS lab. The lab code and raw output are in the repo. Drafted with AI assistance and reviewed by me._
