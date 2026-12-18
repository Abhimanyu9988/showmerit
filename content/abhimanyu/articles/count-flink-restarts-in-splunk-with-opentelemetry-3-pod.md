---
title: 'Count Flink Restarts in Splunk With OpenTelemetry: 3 Pod Deletions, 7 Restarts'
description: Flink can say RUNNING for 40 seconds after its TaskManager died. How to count Flink restarts with OpenTelemetry and
  Splunk, and what to alert on.
date: '2026-11-16'
linkedin_date: '2026-11-17'
author: Abhimanyu Bajaj
tags:
- kubernetes
- opentelemetry
- splunk
- aws
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/count-flink-restarts-in-splunk-with-opentelemetry-3-pod
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/evidence
region: eu-central-1
laptop_check: false
linkedin: 'Your Flink job says RUNNING. Your pods look healthy.

  It may still be restarting.


  I deleted a TaskManager pod 5 times on EKS:

  → Job state, first 2 deletions: RESTARTING for about 5 s, then RUNNING again

  → Kubernetes metrics in Splunk, first 2 deletions: available 1, container restarts 0


  Flink''s own counter: 3 deletions, 7 restarts.

  With the OpenTelemetry Flink receiver, Splunk counted 7 too, at the same two instants.

  Each restart was in a Splunk point 17 to 21 s later.


  I ran the upstream contrib Collector next to the Splunk agent for it. The whole config is in the post.


  Every step and the raw output:

  https://showmerit.com/abhimanyu/articles/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/


  I''ve proposed a restart-time metric for the OpenTelemetry Flink receiver:

  https://github.com/open-telemetry/opentelemetry-collector-contrib/issues/53170

  Want to build it? Comment there and I''ll help you get started.


  #ApacheFlink #OpenTelemetry #Splunk #Kubernetes'
---

I deleted a Flink TaskManager pod five times on EKS, in two phases. In the first two deletions, Flink restarted the job and reported RUNNING again about 5 seconds later, Kubernetes had a new pod Ready in 2 seconds, and **the Kubernetes metrics in Splunk Observability Cloud didn't move**: available replicas 1 in every 10 s point, container restarts 0.

*Updated 18 December 2026: what happens when a TaskManager is killed instead of deleted, on Flink 1.20.6 and 2.3.1. [Flink usually said RUNNING for another 40 seconds](#why-does-flink-say-running-when-the-taskmanager-is-dead). I also had the checkpoint interval wrong: it's 2 seconds, not 5. And the receiver can now report [how long the job spent restarting](#how-do-i-measure-the-total-time-flink-spent-restarting). The new tests ran without AWS or Splunk, and the Splunk results from November haven't changed.*

Flink's own restart counter told a different story. In the second phase, **3 pod deletions added 7 to Flink's `numRestarts`**, and with the **OpenTelemetry Flink receiver** sending to Splunk, Splunk's `flink.job.restart.count` rose by **exactly 7** over the same window. Each restart was in a Splunk data point 17 to 21 seconds after Flink's REST API showed it.

> **TL;DR**
> - Job state: the first RESTARTING stretch after each deletion lasted 5.0 to 5.1 s. A dashboard that polls state every 10 s or more can miss stretches that short.
> - Kubernetes view in Splunk, first two deletions: `k8s.deployment.available` stayed at 1 in every 10 s point (rollup min) while `kubectl` saw 0 for about 2 s, and `k8s.container.restarts` stayed at 0, because a deleted pod is replaced, not restarted.
> - Flink's restart counter: +1 per deletion in the first phase, but +3, +2 and +2 in the second. Splunk's counter matched Flink's REST API: +7 and +7.
> - If the TaskManager is killed and can't say goodbye, the restart counter is late too. Watch for completed checkpoints that stop.
> - The receiver also sent checkpoint counters and JVM GC for both the JobManager and the TaskManagers: 29 `flink.*` metric names in all.

![Flink's numRestarts read every second against Splunk's flink.job.restart.count in 10 second points, both rising from 2 to 9 over three pod deletions](/abhimanyu/articles/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/cover.png)

## Why restarts, not job state

A Flink job with a restart strategy heals itself: lose a TaskManager and it goes RESTARTING, then RUNNING again. For background on watching restarts and checkpoints, see Flink's [monitoring guide](https://flink.apache.org/2019/02/21/monitoring-apache-flink-applications-101/) and the [AWS Managed Flink lifecycle post](https://aws.amazon.com/blogs/big-data/part-2-deep-dive-into-the-amazon-managed-service-for-apache-fink-application-lifecycle). Two Flink issues frame what I measured: [FLINK-23807](https://issues.apache.org/jira/browse/FLINK-23807) ("use numRestarts to detect restarts in tests") and [FLINK-34907](https://issues.apache.org/jira/browse/FLINK-34907) ("jobRunningTs should be the timestamp that all tasks are running").

I'm a code owner of the OpenTelemetry Flink metrics receiver, so I wanted numbers: what job state, Kubernetes and Splunk each show when a TaskManager disappears, and whether the receiver's restart count in Splunk matches Flink's own.

## The setup

- **EKS**, two nodes. Flink 1.20.5 (`flink:1.20-java17`) as a session cluster: one JobManager, one TaskManager with 2 slots.
- **The job:** Flink's StateMachine example at parallelism 2, fixed-delay restarts with a 5 s delay, and a checkpoint every 2 s. My Flink config says 5 s, but the example job sets its own interval, and that one wins.
- **Splunk OTel Collector chart 0.163.1** on the cluster, which sends the Kubernetes metrics.
- **A watcher** on the other node read Flink's REST API once a second: job state, tasks running, `numRestarts`, checkpoint counts, plus Flink's own state-change timestamps.
- **Deleting the TaskManager pod** stands in for losing a TaskManager pod, as in a node drain or an eviction. Killed processes and containers restarting in place came later, in the [December test](#why-does-flink-say-running-when-the-taskmanager-is-dead).

Phase 1 had no Flink receiver and two deletions 45 s apart. Phase 2 added the receiver and three deletions 49 to 54 s apart (the lab waits for RUNNING, then 30 s).

## Phase 1: what job state and Kubernetes showed

Two deletions, 45 seconds apart:

| Deletion | Flink RESTARTING after | Not RUNNING | New pod Ready after | `kubectl` available min | Splunk available min | Flink restarts |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 1.2 s | 5.1 s | 2.0 s | 0 | 1 | +1 |
| 2 | 1.1 s | 5.0 s | 2.0 s | 0 | 1 | +1 |

"Not RUNNING" runs from Flink's RESTARTING timestamp to its next RUNNING timestamp. My one-second samples never caught the job saying RUNNING with a task not yet running, so a RUNNING-before-tasks gap like the one FLINK-34907 is about didn't show at this sampling; a gap under a second could still be there.

`kubectl` read 0 available TaskManagers for about 2 seconds each time. I read `k8s.deployment.available` in Splunk with `rollup='min'`, so a dip inside a 10 s point would survive, and every point was 1. The chart sets no `collection_interval` for its `k8s_cluster` receiver, which reports every 10 s by default, so a 2-second replacement usually falls between two reports. That's why Flink's own restart counter is the signal to bring into Splunk for this.

`k8s.container.restarts` stayed at 0 too. Splunk held a series for 3 TaskManager pods: the original and two replacements, each with 0 restarts. A deleted pod is replaced, so the restart count of a container never moves.

![Splunk chart of k8s.deployment.available for flink-taskmanager with rollup min, from my Splunk org](/abhimanyu/articles/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/step-1.png)

## Phase 2: the receiver in Splunk

For the Flink receiver I ran the upstream contrib Collector (0.165.0) next to the Splunk agent, sending OTLP to the agent on its node. This is the config from the lab's `k8s/30-collector.yaml`:

```yaml
receivers:
  flink_metrics:
    endpoint: http://flink-jobmanager:8081
    collection_interval: 10s
processors:
  resource:
    attributes:
      - {key: deployment.environment, value: flink-lab, action: upsert}
  batch:
    timeout: 5s
exporters:
  otlphttp:
    endpoint: http://${env:HOST_IP}:4318
service:
  pipelines:
    metrics:
      receivers: [flink_metrics]
      processors: [resource, batch]
      exporters: [otlphttp]
```

`HOST_IP` comes from the pod's `status.hostIP`. Collector 0.165.0 logs that `otlphttp` is a deprecated alias for `otlp_http`.

The `batch` processor in this config has been deprecated too. In a later lab I tested [moving batching from the batch processor to sending_queue](https://showmerit.com/abhimanyu/articles/batch-processor-deprecated-size-sending-queue-in-items/).

Then three more deletions. Flink's `numRestarts` rose by 3 for the first, then 2 and 2: 7 restarts from 3 deletions. The first RESTARTING stretch after each was still 5.0 s, but it wasn't the whole story: the job was back at RUNNING with its count settled 21, 16 and 16 s after the deletions, and the watcher saw RESTARTING in 33 of 152 one-second samples, against 8 of 80 in phase 1.

To compare like with like, the lab read both counts at the same two instants, 11:24:50 and 11:27:20 UTC, with no restart within 15 seconds of either:

| | At 11:24:50 | At 11:27:20 | Increase |
| --- | --- | --- | --- |
| Flink REST API `numRestarts` | 2 | 9 | +7 |
| Splunk `flink.job.restart.count` | 2 | 9 | +7 |

Splunk lists `flink.job.restart.count` as a `CUMULATIVE_COUNTER`, and I read it with `rollup='latest'`, so each point holds the running total, not a per-point delta. Here's the chart in Splunk, with the same SignalFlow:

```text
data('flink.job.restart.count', filter=filter('deployment.environment', 'flink-lab'), rollup='latest').max().publish()
```

![Splunk chart of flink.job.restart.count rising in steps from 2 to 9 between 11:25 and 11:27 UTC](/abhimanyu/articles/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/step-2.png)

## How soon Splunk showed each restart

For each of the 7 restarts, from the second Flink's REST API first showed it:

- **To the end of the first 10 s Splunk point holding it:** 17 to 21 s.
- **To a Splunk query that returned it**, polling every 3 s during the deletions: 20 to 25 s.

The receiver reads every 10 s and the batch processor waits up to 5 s, so most of that delay is the path I chose. A 5 s `collection_interval` should shorten it; I didn't test that.

## Checkpoints and JVM GC

Between the same two instants, failed checkpoints matched: +2 in Flink, +2 in Splunk. Completed checkpoints were +53 in Flink's REST API and +58 in Splunk. A 10 s Splunk point holds a value scraped somewhere inside it, and with a checkpoint every 2 s that timing can shift each instant by up to 5. So timing alone can explain the gap of 5. I'd still use completed checkpoints in Splunk as a rate, not an exact tally.

`flink.jvm.gc.collections.count` arrived for the JobManager (G1 young and old generation, 2 series) and for the TaskManagers (8 series across the pods).

## Why does Flink say RUNNING when the TaskManager is dead?

Because nobody told the JobManager. With a normal pod deletion, like the ones above, the TaskManager gets a shutdown signal and time to sign off, and the job went to RESTARTING within about two seconds. In December I killed the process and deleted its pod, which is roughly what you get when a node disappears. Flink kept saying RUNNING for another 41 to 42 seconds.

Nothing was running. Flink's REST API listed both tasks as RUNNING the whole time, and a replacement TaskManager was registered within 6 seconds and sat there with nothing to do. It only got the tasks once Flink gave up on the old one.

| What I did | Flink | Job left RUNNING after | Next checkpoint after |
| --- | --- | --- | --- |
| Deleted the pod | 1.20.6 | 0.1 s | 6 to 10 s |
| Deleted the pod | 2.3.1 | 0.1 to 0.3 s | 6 to 10 s |
| Killed the process and deleted the pod | 1.20.6 | 41 to 42 s | 48 to 51 s |
| Killed the process and deleted the pod | 2.3.1 | 41 to 42 s | 48 to 52 s |
| Killed the process, container restarted in the same pod (an out-of-memory kill looks like this) | 1.20.6 | 10 to 18 s | 19 to 35 s |

That's six tries per row on a local kind cluster ([raw output](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/flink-one-pod-deletion-how-many-restarts)). The checkpoint times can read about 3 seconds high, because Flink's REST answers can be that old.

RUNNING isn't proof after a restart either. When the container restarted in the same pod, the job said RUNNING 5 to 12 seconds before there was a TaskManager to run it. That was 3 of the 6 tries. In the other three the TaskManager was back first.

## How can I notice a dead Flink TaskManager sooner?

Alert on completed checkpoints that stop. After a kill with the pod deleted, the OpenTelemetry Flink receiver's `flink.job.checkpoint.count` for completed checkpoints showed the same number 5 or 6 times in a row, 10 seconds apart, and the restart count took 47 to 60 seconds to move. After a normal deletion I never saw the same number more than twice.

My job checkpoints every 2 seconds, so a frozen count stands out fast. If yours checkpoints once a minute, give the alert a few minutes.

Flink can also check more often. This goes in the JobManager's config (the default is 10 s):

```yaml
heartbeat.interval: 2000  # ms
```

With it, Flink noticed after 20 to 21 seconds, six times out of six. It also means more heartbeat traffic between the JobManager and the TaskManagers, so try it on a test cluster first.

Going by Flink's docs it should be quicker still: "The detection time is heartbeat.interval * heartbeat.rpc-failure-threshold", so 20 s by default and 4 s with that line. I don't know why a lost pod takes longer.

A longer restart delay doesn't help. I tried 20 s instead of 5 s, and all it changed was how long Flink waited after it had noticed. It noticed after 40 to 44 seconds in four tries and after 20 to 22 in two, and I can't explain those two.

## Run it in your own account in 3 steps

### Step 1: Create the cluster (the EKS cluster took 7m28s in my run)

```bash
git clone https://github.com/Abhimanyu9988/showmerit.git
cd showmerit/labs/count-flink-restarts-in-splunk-with-opentelemetry-3-pod
export AWS_REGION=eu-central-1 TF_VAR_region=eu-central-1 LAB_NAME=flink-lab TF_VAR_lab_name=flink-lab
export SPLUNK_REALM=us1 SPLUNK_ACCESS_TOKEN=your-ingest-token SPLUNK_API_TOKEN=your-api-token
terraform init && terraform apply -auto-approve
```

### Step 2: Without the receiver (about 6 minutes)

Run `./reproduce.sh`. It installs the Splunk OTel Collector chart, starts Flink and the job, deletes the TaskManager twice, and reads the Kubernetes metrics back from Splunk next to `kubectl`.

### Step 3: With the receiver (about 4 minutes)

Run `./fix.sh`. It starts the contrib Collector with the Flink receiver, deletes the TaskManager three more times, and compares Splunk's counters with Flink's REST API at the same instants.

To alert on it, a detector on the increase of `flink.job.restart.count` per job over a few minutes catches restarts that job state and pod health don't show. Pair it with [an alert on completed checkpoints](#how-can-i-notice-a-dead-flink-taskmanager-sooner), because the restart count is late when a TaskManager is killed.

## How do I measure the total time Flink spent restarting?

In November the receiver couldn't tell you. It counted restarts, not how long they took. I asked for that metric in [issue #53170](https://github.com/open-telemetry/opentelemetry-collector-contrib/issues/53170), and [another contributor built it](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/53989). It's in Collector contrib from 0.167.0. I tried 0.165.0 and 0.166.0 too, and they refuse the setting.

It's off by default, and so is the total in Flink it reads, so you need a line on both sides. In Flink's config ([metrics page](https://nightlies.apache.org/flink/flink-docs-release-1.20/docs/ops/metrics/)):

```yaml
metrics.job.status.enable: [CURRENT_TIME, TOTAL_TIME]
```

And in the receiver's:

```yaml
receivers:
  flink_metrics:
    endpoint: http://flink-jobmanager:8081
    collection_interval: 10s
    metrics:
      flink.job.restarting.time:
        enabled: true
```

I took the TaskManager away 16 times, on Flink 1.20.6 and 2.3.1. Every time the new metric grew by exactly as many milliseconds as Flink's own `restartingTimeTotal`, about 5 seconds per restart with my 5-second restart delay. Because it's a running total, a 5-second outage between two readings still shows up in the next one.

If you forget Flink's line, the receiver sends nothing for this metric.

It only counts the time Flink itself calls RESTARTING. Four of the 16 times I killed the TaskManager instead of stopping it. Flink said RUNNING for another 12 to 16 seconds (this test ran in plain Docker, in the Kubernetes test above it was over 40), and none of that is in the total. So keep the alert on completed checkpoints next to it.

## Clean up (the cluster costs money while it runs)

```bash
./cleanup.sh
terraform destroy -auto-approve
```

## What I didn't test

- **Why some deletions counted more than one restart.** The first phase counted one per deletion and the second phase two or three, with the receiver running and the deletions 49 to 54 s apart instead of 45 s. I couldn't repeat it in December: all 42 times I took a TaskManager away, with the receiver running, Flink counted one restart. I still don't know what happened on EKS.
- **Total time not RUNNING per deletion** when it counted several restarts. I measured the first RESTARTING stretch and the RESTARTING samples per phase.
- **Other failures:** a crashing job, a lost JobManager, or a real node failure. The December test kills the process and deletes the pod, but the node stays up.
- **The December tests in Splunk.** They read Flink's REST API and the receiver's own output, on a one-node kind cluster and, for the restart time, in plain Docker.
- **Scale.** One job, one TaskManager with 2 slots, one restart strategy, and a 10 s collection interval.

## Sources

- [Monitoring Apache Flink Applications 101](https://flink.apache.org/2019/02/21/monitoring-apache-flink-applications-101/)
- [Deep dive into the Amazon Managed Service for Apache Flink application lifecycle (part 2)](https://aws.amazon.com/blogs/big-data/part-2-deep-dive-into-the-amazon-managed-service-for-apache-fink-application-lifecycle)
- [FLINK-34907: jobRunningTs should be the timestamp that all tasks are running](https://issues.apache.org/jira/browse/FLINK-34907)
- [FLINK-23807: use numRestarts to detect restarts in tests](https://issues.apache.org/jira/browse/FLINK-23807)
- [Flink 1.20 metrics: job status metrics](https://nightlies.apache.org/flink/flink-docs-release-1.20/docs/ops/metrics/)
- [Flink heartbeat settings, defaults and detection time](https://apache.googlesource.com/flink/+/master/docs/layouts/shortcodes/generated/heartbeat_manager_configuration.html)
- [December test: script and raw output of both runs](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/flink-one-pod-deletion-how-many-restarts) (needs Docker, kind and kubectl, about 33 minutes)
- [Restart time test: script and raw output of both runs](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/flink-restarting-time-metric) (needs Docker, about 13 minutes)
- [Flink metrics receiver (OpenTelemetry Collector contrib)](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/main/receiver/flinkmetricsreceiver)

Disclosure: I work at Splunk, part of Cisco, and I'm a code owner of the OpenTelemetry Flink metrics receiver. This is my personal writing; the post isn't sponsored or reviewed by my employer.

---
_I built this in a disposable AWS lab. The [lab code and raw output](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/count-flink-restarts-in-splunk-with-opentelemetry-3-pod) are public. Drafted with AI assistance and reviewed by me._
