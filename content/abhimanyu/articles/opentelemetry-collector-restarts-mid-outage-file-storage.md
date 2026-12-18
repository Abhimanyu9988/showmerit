---
title: 'OpenTelemetry Collector Restarts Mid-Outage: file_storage Kept the Queue'
description: 'OpenTelemetry Collector restarted mid-outage: its in-memory queue lost over 1,100 spans per run. A file_storage persistent queue lost none it had accepted.'
date: '2026-11-30'
linkedin_date: '2026-11-30'
author: Abhimanyu Bajaj
tags:
- opentelemetry
- observability
- kubernetes
- splunk
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/evidence
region: eu-central-1
keep_share_image: true
laptop_check: false
linkedin: "Your monitoring backend goes down. Then Kubernetes replaces the pod holding your waiting data.\nIs that data gone?\n\
  \nThe OpenTelemetry Collector is the open-source agent that carries traces from your apps to tools like Splunk.\nWhile the\
  \ backend is down, it holds spans (the trace records it forwards) in a waiting line called the sending queue.\nBy default,\
  \ that line lives in memory.\n\nI tested it on Amazon EKS: backend switched off, then the OpenTelemetry Collector's pod\
  \ deleted mid-outage.\n60 spans a second, two runs each:\n→ Queue in memory: the new pod started empty. 1,204 and 1,152\
  \ spans the OpenTelemetry Collector had accepted never arrived.\n→ Queue on disk: the new pod brought back 1,120 and 1,095\
  \ spans and delivered every span it had accepted.\n\nThe fix is one line in the exporter, plus the file_storage extension\
  \ on a directory that outlives the pod:\nsending_queue:\n  storage: file_storage\n\nWhat I took away:\n→ A queue on disk\
  \ keeps what the OpenTelemetry Collector already accepted through a restart.\n→ It can't save spans the OpenTelemetry Collector\
  \ never accepted: 288 to 325 per run here.\n→ Give it a directory that outlives the pod, and one OpenTelemetry Collector\
  \ per directory.\n\nEvery config and raw count, from a throwaway AWS account:\n\nhttps://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/\n\
  \nIs your OpenTelemetry Collector's queue in memory or on disk?\n\nI work at Splunk, part of Cisco. Views are my own.\n\n\
  #OpenTelemetry #Observability #Kubernetes #showmerit"
fix_alert:
  bug: https://github.com/open-telemetry/opentelemetry-collector/issues/16705
  name: "Exporting over gRPC, the Collector can lose its whole queue on disk after an outage"
  product: the OpenTelemetry Collector
---
![Splunk APM, service checkout-load, 29 Nov 16:07 to 16:18 Brussels time: request spikes from the four runs, with the two biggest after 4:13 PM](/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/splunk-apm-checkout-load.png)

_Splunk APM during the four runs (29 Nov, 16:07 to 16:18 Brussels time). The two runs after 4:13 PM used file_storage; Splunk APM counted 1,028 and 1,124 spans for them, against 453 and 415 in the two memory runs._

When Kubernetes deleted my gateway OpenTelemetry Collector's pod in the middle of a backend outage, a sending queue on disk (`file_storage`) brought back everything the old pod was holding: **1,120 and 1,095 spans, exactly the old pod's final queue**. Every span the gateway had accepted arrived at the relay in front of Splunk, counted by trace and span ID, in both runs.

It also kept the spans the old pod took while it shut down. The pod went on accepting spans while it shut down (its last metrics read came 12.3 and 9.0 seconds after SIGTERM), so its queue grew from 992 and 960 spans to 1,120 and 1,095, and every one came back. With the same queue in memory, those spans and the whole backlog went with the pod: the replacement started empty, and 1,204 and 1,152 accepted spans never arrived.

*Updated 17 December 2026: this lab exports over HTTP. If yours exports over gRPC, [cap the batch size too](#exporting-over-grpc-cap-the-batch-too). In a separate lab, the same queue settings over gRPC lost 8,200 of 12,000 spans.*

## What I tested

A gateway Collector forwards traces to the backend. When the backend can't be reached, it keeps what it can't send in its sending queue, in memory by default.

A node drain, an eviction or a rollout can land during a backend incident. So I made both happen at once on EKS:

- telemetrygen sent spans to a gateway Collector (contrib 0.165.0), one span per request: 60 a second before the outage, measured in every run.
- About 10 seconds in, the gateway's export target went away. That's a small relay Collector, scaled to 0.
- About 30 seconds in, I deleted the gateway's pod. The script is set to delete it at 25 seconds; in these runs the delete came at 29 to 30 seconds. A one-pod StatefulSet started the replacement on the same node.
- The relay was set to come back 40 seconds in, but the script waited until the old pod was gone, so the old pod couldn't send its queue on its way out. In these runs the old pod was gone at 41 to 45 seconds, and the relay was scaled back at 44 to 49 seconds and ready at 46 to 51 seconds: outages of 32 to 38 seconds.

Both configs are the queue I sized in [last week's lab on the deprecated batch processor](https://showmerit.com/abhimanyu/articles/batch-processor-deprecated-size-sending-queue-in-items/): exporter batching, `sizer: items`, `queue_size: 100000`. The only change is where the queue lives. Two runs each.

I counted three ways: the gateway's own metrics, every span the relay received (counted by trace and span ID, so a duplicate counts once), and Splunk APM.

![Splunk Observability Cloud Kubernetes view of pod gateway-0 in StatefulSet gateway: one otel container Terminated and one Running, with the same for the scrape sidecar](/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/splunk-k8s-gateway-0.png)

_The gateway pod in Splunk Observability Cloud's Kubernetes view: a terminated OpenTelemetry Collector container (otel) and the one that replaced it, each with its scrape sidecar._

## With the queue in memory, the replacement starts empty

The old pod took 14 and 16 seconds to shut down. A sidecar kept reading the gateway's metrics until it stopped answering. In its last read, the queue had gone from 1,073 and 1,024 spans to 16, and the gateway's sent count hadn't moved (704 and 736). The queued spans weren't sent anywhere. The lab measured that they were gone, not how the Collector let go of them while shutting down.

Across both pods, the gateway accepted 2,111 and 1,983 spans. The relay received 907 and 831.

![memory-1: old pod's queue before the delete, in its final read, and the new pod's first read](/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/step-1.png)

## With file_storage, the replacement picks up the queue

With the queue on disk, the new pod's first log lines show it loading the queue:

```text
info	queue/persistent_queue.go:186	Loaded queue metadata ...
info	queue/persistent_queue.go:454	Fetching items left for dispatch by consumers ...
```

It brought back 1,120 and 1,095 spans, exactly the old pod's final queue (a difference of 0 in both runs). After the outage, the gateway sent 2,056 of 2,056 and 2,251 of 2,251 accepted spans. The relay received the same numbers, with no duplicates.

The restart took as long either way: Ready 16 and 18 seconds after the delete in memory, 17 and 14 on disk. After the relay returned, the queue was back to normal in 7 to 10 seconds in every run.

![disk-1: the new pod loads the queue and brings back 1,120 spans](/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/step-2.png)

## Exporting over gRPC? Cap the batch too

`batch: enabled: true` has no upper limit by default. After an outage, the waiting spans can go out as one big batch, and an OpenTelemetry Collector that receives over gRPC refuses anything above 4 MiB unless you raise its limit. The sender doesn't retry that error. It drops the batch:

```text
Exporting failed. Dropping data.
rpc error: code = ResourceExhausted desc = grpc: received message after decompression larger than max 4194304
"dropped_items": 8200
```

I tested it on 17 December in a separate lab with no cloud: 12,000 spans of about 1 KB sent while the backend was down, on contrib 0.165.0 and 0.167.0. Each row below is 8 tries on two machines, with the gateway restarted during the outage. All 8 tries in a row gave the same count:

| Exporter | Batch settings | Accepted spans lost |
| --- | --- | --- |
| HTTP (this article's setup) | `enabled: true` | 0 of 12,000 |
| gRPC | `enabled: true` | 8,200 of 12,000 |
| gRPC | `max_size` of 3 MB | 0 of 12,000 |

The restart isn't the cause. Over gRPC I lost the same 8,200 when the gateway kept running through the outage, with the queue on disk and in memory.

This is the batch block that lost nothing:

```yaml
exporters:
  otlp:
    sending_queue:
      batch:
        sizer: bytes
        min_size: 1000000
        max_size: 3000000
```

Set both sizes. With `max_size: 2000` alone, counted in spans, the Collector doesn't start, because the default `min_size` is 8,192. If you run the receiving Collector, raising `max_recv_msg_size_mib` on its gRPC receiver also worked: 0 lost at 64 MiB.

To see if this has happened to you, look for `larger than max` in the sending Collector's log, or check whether `otelcol_exporter_send_failed_spans` went up. In the lab it showed exactly the 8,200. Every config and count is in the [gRPC batch lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/otel-collector-queue-batch-4-mib-grpc-limit).

The 3 MB batch block also lost nothing with the queue in memory, the default: 0 of 12,000 after an outage, and 0 of 37,200 when big requests made the Collector split its batches (8 tries each).

One setting to leave alone is the alpha feature gate `pdata.useProtoPooling`, which is off by default. With that gate on and the queue in memory, the same block lost 885 to 1,362 of 37,200 spans in 8 of 8 tries once batches were split. The Collector logged no error. It's an open bug, [issue 16692](https://github.com/open-telemetry/opentelemetry-collector/issues/16692), and the numbers are in the [max_size lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/otel-collector-max-size-proto-pooling).

## What no queue setting can hold

Plan for this one too: 291 and 289 spans in the memory runs, 288 and 325 in the disk runs were generated by the sender and never accepted by either gateway pod. A queue only holds what the Collector has received. The sender also generated fewer than 3,000 spans in 50 seconds in every run (2,272 to 2,576); the lab didn't measure why. I didn't test what covers that gap, such as a second gateway replica or retries in the sender. If you add retries, limit them: in another lab, instant retries left a [service still down after its dependency recovered](https://showmerit.com/abhimanyu/articles/service-still-down-after-the-dependency-recovered-retry-storm-in-splunk/).

## The numbers

| Run | Sent by the app | Accepted | Queue at the delete | Queue in the old pod's final read | Brought back | Arrived at the relay | Accepted, never arrived |
| --- | --- | --- | --- | --- | --- | --- | --- |
| memory-1 | 2,402 | 2,111 | 1,073 | 16 | 0 | 907 | 1,204 |
| memory-2 | 2,272 | 1,983 | 1,024 | 16 | 0 | 831 | 1,152 |
| disk-1 | 2,344 | 2,056 | 992 | 1,120 | 1,120 | 2,056 | 0 |
| disk-2 | 2,576 | 2,251 | 960 | 1,095 | 1,095 | 2,251 | 0 |

Both configs held a similar backlog at the delete.

The lab's own summary, from the AWS run:

```text
run       rate/s generated  accepted    sent relay_unq relay_all q_before restored   ready_s acc_unsent  drain_s complete
memory-1    60.0      2402      2111     907      907      907      16       0        16      1204        7        1
memory-2    60.0      2272      1983     831      831      831      16       0        18      1152        9        1
disk-1      60.0      2344      2056    2056     2056     2056    1120    1120        17         0       10        1
disk-2      60.0      2576      2251    2251     2251     2251    1095    1095        14         0        7        1
```

Splunk APM, further down the line: 453 and 415 spans for the load service in the memory runs, 1,028 and 1,124 in the disk runs. In every run that's about half the relay's count, within 2 spans. The lab read the same count split by span kind, and both parts read 0, so it doesn't explain the factor of 2. As a relative check it agrees with the relay: disk-1 held 2.27 times as many spans as memory-1 in both counts. The program, per run window:

```text
data('spans.count', filter=filter('sf_environment', '<lab name>') and filter('sf_service', 'checkout-load'), rollup='delta').sum().publish()
```

![Lab summary of all four runs](/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/step-3.png)

## Does the OpenTelemetry Collector lose data when it restarts?

It can, if it restarts while the backend is down. By default, the spans it can't send wait in memory. When I deleted the gateway's pod during an outage, 1,204 and 1,152 spans it had already accepted never arrived. With the queue on disk, every accepted span arrived in both runs. I didn't test a restart with the backend up.

## How do I make the Collector's sending queue persistent?

Three changes: add the `file_storage` extension with a directory, list it under `service.extensions`, and set `storage: file_storage` under the exporter's `sending_queue`. The Collector's own code calls this a persistent queue, as the `persistent_queue.go` log lines above show. The config I tested is below.

## Do I need a PersistentVolume for file_storage?

Not if the new pod always starts on the same node. I pinned the gateway to one node, and a `hostPath` directory was enough there. If the pod can move to another node, plan for a PersistentVolume, because a `hostPath` stays on the old node and the new pod starts empty. I didn't test a PersistentVolume.

## Try it yourself

The disk config adds the extension and one line to the exporter:

```yaml
extensions:
  file_storage:
    directory: /var/lib/otelcol/queue/${env:LAB_RUN}
    create_directory: true
exporters:
  otlphttp:
    endpoint: http://relay:4318
    retry_on_failure:
      max_interval: 5s
    sending_queue:
      storage: file_storage
      sizer: items
      queue_size: 100000
      batch:
        enabled: true
service:
  extensions: [file_storage]
```

In this lab, an init container hands the node directory to user and group 10001, the user the Collector runs as:

```yaml
initContainers:
  - name: queue-dir
    image: public.ecr.aws/docker/library/busybox:1.36
    command: ["sh", "-c", "chown 10001:10001 /q && ls -lnd /q"]
```

The load:

```bash
telemetrygen traces --otlp-http --otlp-endpoint=gateway.demo.svc.cluster.local:4318 --otlp-insecure \
  --batch=false --workers=4 --rate=15 --duration=50s --service=checkout-load --allow-export-failures
```

Things to plan for:

- A StatefulSet starts the replacement only after the old pod is gone, so two Collectors never open the same queue files.
- A hostPath ties the queue to one node. If the pod moves, it starts empty there. A PersistentVolume follows the pod.
- I didn't measure the disk's CPU and I/O cost.
- I capped the retry interval at 5 s in both configs so drains were comparable.
- Exporting over gRPC instead of HTTP? Add a `max_size` to the batch, [as tested above](#exporting-over-grpc-cap-the-batch-too).
- One setup: one pod on one node, one load shape, one restart point, two runs each.

Every script and the raw output of every run are in the [lab folder](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage).

## Every file in this lab

Everything above runs from these files. Open any of them to copy it, or clone the repo as shown:

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/README.md)
- [`check-run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/check-run.sh)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/check.sh)
- [`cleanup.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/cleanup.sh)
- [`fix.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/fix.sh)
- [`k8s/20-load.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/k8s/20-load.yaml)
- [`k8s/30-gateway.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/k8s/30-gateway.yaml)
- [`k8s/40-stats.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/k8s/40-stats.yaml)
- [`lib.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/lib.sh)
- [`main.tf`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/main.tf)
- [`measure.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/measure.sh)
- [`providers.tf`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/providers.tf)
- [`reproduce.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/reproduce.sh)
- [`restart.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/restart.sh)
- [`splunk.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/splunk.sh)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-collector-restarts-mid-outage-file-storage/evidence): the raw output of my run

## Sources

- [Resiliency, OpenTelemetry Collector docs](https://opentelemetry.io/docs/collector/resiliency/)
- [Data Persistence in the OpenTelemetry Collector, Splunk Community Blog](https://community.splunk.com/t5/Community-Blog/Data-Persistence-in-the-OpenTelemetry-Collector/bc-p/753121)
- [Restart with a large file_storage backlog, opentelemetry-collector-contrib issue 52868](https://github.com/open-telemetry/opentelemetry-collector-contrib/issues/52868)
- [received message after decompression larger than max, opentelemetry-collector issue 10025](https://github.com/open-telemetry/opentelemetry-collector/issues/10025)
- [Spans lost when a batch is split with pdata.useProtoPooling on, opentelemetry-collector issue 16692](https://github.com/open-telemetry/opentelemetry-collector/issues/16692)

I work at Splunk, part of Cisco. Views are my own.
