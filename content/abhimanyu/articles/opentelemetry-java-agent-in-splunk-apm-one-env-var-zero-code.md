---
title: 'OpenTelemetry Java Agent in Splunk APM: One Env Var, Zero Code, Full Service
  Map'
description: 'One environment variable adds the OpenTelemetry Java agent: 2 Spring Boot services on a Splunk APM map, no code change, startup about 2.5 times as long.'
date: '2026-11-05'
author: Abhimanyu Bajaj
tags:
- opentelemetry
- java
- kubernetes
- splunk
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/evidence
region: eu-central-1
keep_share_image: true
linkedin: 'Adding tracing to a Java service usually starts with a code change.

  Mine took one environment variable. Same jar, same image.


  I attached the OpenTelemetry Java agent to two Spring Boot services and watched
  what Splunk APM drew.


  → The JVM reads JAVA_TOOL_OPTIONS when it starts

  → That one variable attached the agent

  → Splunk APM built the service map, including Postgres


  What appeared:

  3 services on the map

  4 spans in one order request

  19 metric names from the JVM and connection pool


  p95 stayed about level: 17.91 ms before, 18.48 ms after.


  So a platform team can show a service team its traces on day one, before anyone
  writes a span. The post also covers the memory and startup numbers to plan for.


  I built and tested this in a throwaway AWS account, and the post has every step:

  Read it here: https://showmerit.com/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/


  What would you show a Java team first?


  #OpenTelemetry #Java #Kubernetes #Observability'
---

![APM-style dashboard charted from real Splunk series for the lab run: a service map of orders, inventory and an inferred Postgres node, with 3 services, 4 spans and 19 metric names, plus request rate, latency and JVM memory graphs.](/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/cover.png)

One environment variable put two Spring Boot services on a Splunk APM service map, with no code change and no new image. Splunk showed **3 services, 4 spans per request and 19 metric names**, including a Postgres node that runs no agent.

That's the day-one result I want to hand a Java team. Turn the agent on, and they can see their dependencies, routes and database calls before anyone writes a span.

*Updated 17 December 2026: I repeated the agent part twice, without AWS or Splunk, on agent 2.33.1 and the newer 2.34.0. Both gave the same spans and metrics. New below: [startup time at three CPU limits](#how-much-longer-does-a-java-service-take-to-start-with-the-agent), [HTTP metrics](#does-the-java-agent-send-http-metrics), and a higher memory figure to plan for. The Splunk results are from the November run and are unchanged.*

I work a lot with Java instrumentation inside Kubernetes clusters, so I built this with real services and kept the raw output. Here's what appeared, what to plan for, and how to build it yourself.

> **TL;DR**
> - **What you get:** a Splunk APM service map, request traces, and JVM and connection pool metrics from a Spring Boot service, with no code change.
> - **How:** the JVM reads `JAVA_TOOL_OPTIONS`, so one variable attaches and configures the agent.
> - **The proof:** the jar's hash stayed the same, Splunk found 3 services including Postgres, and one request showed 4 spans.
> - **Time:** about 8 minutes for the cluster, then about 5 and 12 for the two scripts.

## One variable, no new image

The JVM [picks up `JAVA_TOOL_OPTIONS` when it starts](https://docs.oracle.com/javase/8/docs/technotes/guides/troubleshoot/envvars002.html), so you can attach the agent without touching the image, the entrypoint or the code:

```bash
for s in orders inventory; do
  kubectl -n demo set env "deployment/$s" "JAVA_TOOL_OPTIONS=-javaagent:/lab/opentelemetry-javaagent.jar -Dotel.service.name=$s -Dotel.exporter.otlp.endpoint=http://\$(HOST_IP):4318 -Dotel.resource.attributes=deployment.environment=$LAB_NAME,deployment.environment.name=$LAB_NAME -Dotel.logs.exporter=none" >/dev/null
done
```

This is the upstream OpenTelemetry Java agent 2.33.1 with Splunk OTel Collector chart 0.163.1 and Spring Boot 3.5.6. That value attaches the agent, names the service, points it at the Collector on the same node, and sets the environment you filter by in APM. It also turns log export off for this lab. `HOST_IP` comes from the pod's own spec.

After the rollout, the jar's hash still matched:

```text
orders jar: e9c6db24a1e342f6bae103fb67b936724fa187e3aa40aa7a04e5b61514780d01  /lab/app.jar
jar unchanged from the before run
```

The Splunk OTel Collector was already running before I measured anything, and Splunk was receiving the cluster's own data. So the agent is the only thing that changed:

```text
cluster metric time series in Splunk: 2098
agent metric names in Splunk before the change: 0
```

## What Splunk drew for you

Splunk APM built the map by itself, and that includes Postgres, which runs no agent:

```text
postgresql:postgres inferred=true
inventory inferred=false
orders inferred=false
inventory -> postgresql:postgres
orders -> inventory
```

The load generator chose its own trace ID, so I could fetch one exact request from Splunk. It held 4 spans: `GET /orders/{id}` and an outgoing `GET` in `orders`, then `GET /stock/{id}` and `SELECT postgres.stock` in `inventory`. Those are route templates and a table name, written by no one on the app team.

The 19 metric names were 12 from the JVM, such as `jvm.memory.used` and `jvm.gc.duration`, and 7 from the connection pool, such as `db.client.connections.usage`. The map was there at my first check, 109 seconds after traffic started, and the trace was readable by 208 seconds.

![JVM memory and thread graphs for orders and inventory, charted from real Splunk series for the lab run](/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/step-4.png)

Requests stayed healthy throughout: the runs served 1179 and 1196 requests with 0 errors.

![Service map with request rate and orders latency graphs, charted from real Splunk series for the lab run](/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/step-2.png)

![One order request: 4 spans across orders and inventory, charted from the Splunk trace output](/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/step-3.png)

## What to plan for before you roll it out

Same jar, image, nodes, Collector and load:

| Measure | Without agent | With agent |
| --- | --- | --- |
| Order request p95 | 17.91 ms | 18.48 ms |
| `orders` resident memory | 245812 kB | 349812 kB |
| `inventory` resident memory | 240756 kB | 355916 kB |
| `orders` startup, median | 11.107 s | 29.095 s |
| `inventory` startup, median | 11.065 s | 28.382 s |

- **Requests:** the 0.57 ms p95 change comes from one 60-second window on each side, so read it as no large change.
- **Memory:** resident memory rose 101.6 to 112.5 MiB with the heap fixed at 256 MiB, so size limits from resident memory, not from `-Xmx` alone. In the December rerun it rose more, by 131 to 183 MiB per service, so plan for the higher number.
- **Startup:** the agent does its setup when the JVM starts, so give startup probes room. This node was deliberately tight: two JVMs restarting together on a burstable `t3.large`, beside Postgres and the Collector, at 100m CPU requests. An 11-second baseline for a two-endpoint app shows that, so measure your own service instead of copying these figures.

The startup side keeps improving, too. Maintainers have a [startup PR in review](https://github.com/open-telemetry/opentelemetry-java-instrumentation/pull/21033) that reports a 5.19% cut on their benchmark, and the [OpenTelemetry performance guide](https://opentelemetry.io/docs/zero-code/java/agent/performance/) covers tuning.

## How much longer does a Java service take to start with the agent?

In my tests, about 2.5 times as long, whatever the CPU limit. With half a CPU, this small Spring Boot app took about 13 to 15 seconds to start without the agent and 31 to 36 seconds with it.

| CPU limit for the container | No agent | Agent 2.33.1 | Agent 2.34.0 |
| --- | --- | --- | --- |
| None (4 CPUs on the machine) | 2.1 s / 1.9 s | 5.0 s / 4.9 s | 5.3 s / 4.8 s |
| 1 CPU | 6.9 s / 6.1 s | 17.0 s / 15.7 s | 17.1 s / 15.3 s |
| 0.5 CPU | 14.5 s / 12.8 s | 36.1 s / 31.4 s | 36.3 s / 32.6 s |

Each cell shows the median of three starts on the first machine, then on the second ([run 50107316846](https://github.com/Abhimanyu9988/showmerit/actions/runs/50107316846)). The slowest single start took 37.0 seconds.

So the CPU limit decides how much you notice. With no limit the agent cost about 3 seconds here. At half a CPU it cost about 20. If your pods have a small CPU limit, time a start with the agent and set the startup probe above that before you roll it out.

## Does the Java agent send HTTP metrics?

Yes. With the settings in this article, both services sent `http.server.request.duration`, and `orders`, the one that calls another service, also sent `http.client.request.duration`. I read them at a plain OpenTelemetry Collector, on both agent versions.

In November I found no `http.*` names in Splunk and couldn't say why. This shows the agent does send them. It doesn't show what happened to them on the way to Splunk, or in my lookup there.

The Collector received 25 metric names in every test: the same 19 as above, the 2 HTTP ones, and 4 about the agent's own exporter, such as `otlp.exporter.exported`. Without the agent it received nothing.

The traces matched too. Of 14,210 requests, 14,202 had exactly the 4 spans shown above. The other 8, one per test, had two extra Postgres spans.

## How do I add the OpenTelemetry Java agent without changing code?

Set `JAVA_TOOL_OPTIONS` to `-javaagent:` plus the path of the agent's jar, then restart the service. The JVM reads that variable when it starts, so your code and your app's jar stay as they are. The agent's jar has to sit somewhere the container can read it.

The full line I used is [further up](#one-variable-no-new-image).

## Build it yourself in 3 steps

The app is small on purpose: `orders` calls `inventory`, and `inventory` reads Postgres.

### Step 1: Create the cluster (about 8 minutes)

You need your Splunk realm, an ingest token and a read token.

```bash
git clone https://github.com/Abhimanyu9988/showmerit.git
cd showmerit/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code
export AWS_REGION=eu-central-1 LAB_NAME=otel-java TF_VAR_lab_name=otel-java
export SPLUNK_REALM=<realm> SPLUNK_ACCESS_TOKEN=<ingest-token> SPLUNK_API_TOKEN=<read-token>
terraform init && terraform apply
```

### Step 2: Start with no agent (about 5 minutes)

```bash
./reproduce.sh
```

This installs the Collector, builds the jar once in the cluster, restarts each service three times, and sends one order request every 50 ms.

### Step 3: Attach the agent and see it in Splunk (about 12 minutes)

```bash
./fix.sh
```

This sets the variable, repeats the measurements, and reads the results back from the Splunk API. In Splunk APM, filter by your `LAB_NAME` environment to see the map.

## Use it for your own services

- **Start with one team.** Show them their service map and traces, then widen the rollout.
- **Add custom spans where they earn it.** The agent covers routes, calls and queries, and hand-written spans can follow for business steps.
- **Got a queue in the middle?** I also tested how to [trace SQS messages with the OpenTelemetry Java agent](https://showmerit.com/abhimanyu/articles/follow-sqs-messages-through-splunk-apm-with-the-otel-java/).

## Clean up

```bash
./cleanup.sh
terraform destroy
```

## What I didn't test

- **Logs.** I turned log export off, because this lab sends to Observability Cloud only.
- **HTTP metrics in Splunk.** No `http.*` names appeared in my lookup during the 565 seconds it ran. The agent does send them, but I haven't checked again in Splunk.
- **Agent 2.34.0 in Splunk.** The Splunk part ran once, on agent 2.33.1. The December rerun has no Splunk and no Kubernetes in it, only Docker.
- **Other shapes.** Every test used about 20 requests a second and the agent's default settings. In the rerun, p95 changed by between -0.10 and +0.87 ms, so I still read it as no large change.

## Every file in this lab

Everything above runs from these files. Open any of them to copy it, or clone the repo as shown:

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/check.sh)
- [`cleanup.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/cleanup.sh)
- [`fix.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/fix.sh)
- [`k8s/00-build.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/k8s/00-build.yaml)
- [`k8s/10-app.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/k8s/10-app.yaml)
- [`k8s/20-load.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/k8s/20-load.yaml)
- [`main.tf`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/main.tf)
- [`providers.tf`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/providers.tf)
- [`reproduce.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/reproduce.sh)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/evidence): the raw output of my run
- [December rerun](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/java-agent-one-env-var-rerun): needs only Docker, takes about 18 minutes (`bash check.sh`), with the raw output of both runs

## Sources

- [Metrics and attributes collected by the Splunk OTel Java agent](https://help.splunk.com/en/splunk-observability-cloud/manage-data/instrument-back-end-services/instrument-back-end-applications-to-send-spans-to-splunk-apm/instrument-a-java-application/metrics-and-attributes)
- [OpenTelemetry Java agent performance guide](https://opentelemetry.io/docs/zero-code/java/agent/performance/)
- [Startup report in the OpenTelemetry Java repo](https://github.com/open-telemetry/opentelemetry-java-instrumentation/issues/8629)
- [Startup matching PR in the OpenTelemetry Java repo](https://github.com/open-telemetry/opentelemetry-java-instrumentation/pull/21033)
- [JAVA_TOOL_OPTIONS in the Java troubleshooting guide](https://docs.oracle.com/javase/8/docs/technotes/guides/troubleshoot/envvars002.html)

Disclosure: I work at Splunk, part of Cisco. This is my personal writing; the post isn't sponsored or reviewed by my employer.

---
_I built this in a disposable AWS lab. The [lab code and raw output](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code) are public. Drafted with AI assistance and reviewed by me._
