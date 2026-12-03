---
title: 'November: Target Allocator fixes and Flink GC metrics on both sides'
description: In November I had 7 PRs merged in the OpenTelemetry Operator and Collector
  contrib, covering Target Allocator links and tests, Flink JVM GC metrics, and clearer
  component names and docs.
date: '2026-12-01'
author: Abhimanyu Bajaj
tags:
- opensource
- opentelemetry
- kubernetes
- observability
linkedin: '7 OpenTelemetry PRs merged in November. My favorite started with a flaky test.


  An Operator e2e test sometimes left the target allocator in CrashLoopBackOff. The likely cause: an earlier step added an
  EndpointSlice that sent part of the kubernetes Service''s traffic to an address that never answers, and it stayed in place
  for the next step. In my repro, 21 of 40 connections to the Service failed while it was there, and 0 once it was gone.
  The step now removes it right away.


  The rest of the month:

  → Target allocator links now follow the documented route and return the collector''s targets

  → Flink receiver records JVM GC metrics from both JobManager and TaskManager, with G1 or Parallel GC

  → A generated Operator page lists the collector components it has specific support for

  → Azure Data Explorer Exporter now uses azure_data_explorer, with the old name kept as an alias

  → Flink receiver docs list tested versions 1.20.5 and 2.3.0

  → Probabilistic sampler README gained a Warnings section


  Full recap with every PR: https://showmerit.com/abhimanyu/articles/open-source-summary-2026-11/


  What''s the strangest place you''ve found the cause of a flaky test?


  #OpenTelemetry #Kubernetes #OpenSource #Observability'
---

In November I had 7 PRs merged across two OpenTelemetry repositories: three in the Operator and four in Collector contrib. Four of them came with a small reproduction on kind or Docker, so each change shows the behavior it addresses.

> **TL;DR**
> - Made an Operator e2e test clean up a stand-in API server EndpointSlice before the next step.
> - Pointed the target allocator's per-collector `_link` at the route that serves it.
> - Generated a page listing the collector components the Operator has specific support for.
> - Recorded Flink JVM GC metrics from both JobManager and TaskManager, for G1 and Parallel GC.
> - Updated the Flink Metrics Receiver README to the tested Flink versions and the right default endpoint.
> - Renamed the Azure Data Explorer Exporter type to `azure_data_explorer`, keeping the old name as an alias.
> - Added a Warnings section to the probabilistic sampler README.

## The Operator's target allocator got steadier tests and accurate links

### An e2e step now removes its stand-in EndpointSlice before the next step

The `operator-restart` e2e test checks that the Operator's NetworkPolicy follows endpoint changes. To do that it creates a stand-in EndpointSlice for the `kubernetes` Service, pointing at a TEST-NET-3 address. Chainsaw only deletes a step's resources at the end of the test, so that EndpointSlice was still in place during the next step, where the target allocator starts and calls the API server.

kube-proxy sends connections to every endpoint in a Service's EndpointSlices, so part of those calls went to an address that never answers. The target allocator makes those calls before it listens on :8080, which matches the liveness probe failures and CrashLoopBackOff in the issue. In a reproduction on kind with Kubernetes v1.37.0, 40 new connections to `kubernetes.default.svc` all succeeded at baseline, 21 of 40 failed with the stand-in EndpointSlice, and all 40 succeeded again after deleting it.

The test now deletes the EndpointSlice right after its NetworkPolicy assertion, and the collector step's `catch` block prints the target allocator's full pod logs, including the previous container's. The PR calls this a likely cause, since the failed CI runs had no target allocator logs; if the flake returns, the new logs will show why. The test passed three runs in a row locally. It resolves issue #5910.

[open-telemetry/opentelemetry-operator PR 5952](https://github.com/open-telemetry/opentelemetry-operator/pull/5952)

### Target allocator `_link` values now lead to the collector's targets

The target allocator's `GET /jobs/{job}/targets` response includes a `_link` for each collector. Those links had a `/debug` prefix that the route doesn't use, so following one returned HTTP 404. The link now points to the existing `/jobs/{job}/targets?collector_id=...` route, which is also how the target allocator README already documents it.

I reproduced it on Operator v0.163.0 in a kind cluster. The existing `TestServer_TargetsHandlerNoCollectorID` test now follows the returned `_link` and checks for HTTP 200 with the collector's targets; it fails without the change and passes with it. The PR adds a changelog entry and resolves issue #5897.

[open-telemetry/opentelemetry-operator PR 5924](https://github.com/open-telemetry/opentelemetry-operator/pull/5924)

### A generated page lists the components with specific Operator support

The Operator now has `docs/collector/supported-components.md`, a list of the receivers, processors, exporters, extensions and accepted aliases in its component registries. It is generated from the registries by `hack/gen-component-docs`, `make update` runs it, and `ensure-update-is-noop` fails if the page drifts from the code.

The page also explains what happens for receivers that aren't listed: the Operator still infers ports from a top-level `endpoint` or `listen_address`, but not from nested fields such as `tcp.listen_address`. I showed this on Operator 0.162.0 and collector-contrib 0.162.0 on kind, with three collectors that differ only in the receiver: `tcp_log` and `datadog` got their ports exposed, and `syslog`, with its port in `tcp.listen_address`, was listening on 5142 with no Service port for it. The PR is part of issue #5742.

[open-telemetry/opentelemetry-operator PR 5850](https://github.com/open-telemetry/opentelemetry-operator/pull/5850)

## The Flink Metrics Receiver covers more JVMs

### JVM GC metrics are recorded for both JobManager and TaskManager

The Flink Metrics Receiver mapped Parallel GC (`PS_*`) metric names for the JobManager and G1 (`G1_*`) names for the TaskManager. So with Flink's default G1 collector, JobManager GC metrics weren't recorded, and with Parallel GC, TaskManager GC metrics weren't. Both components now share one mapping that recognizes G1 and Parallel GC, reusing the generated `MapAttributeGarbageCollectorName` mapping with no new metric definitions.

I compared Collector v0.164.0 with the updated receiver against Apache Flink 1.20.5 in Docker. With either garbage collector, the updated receiver records GC metrics from both components. A new `TestProcessGarbageCollectorMetrics` covers both components and both collectors; two of its four cases fail without the change and all four pass with it. It is part of issue #52405 and adds a changelog entry. Support for additional garbage collectors is a separate PR, now in review.

[open-telemetry/opentelemetry-collector-contrib PR 52450](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52450)

### The receiver README lists the Flink versions it was tested on

Following the same compatibility check in issue #52405, which tested `otelcol-contrib` v0.164.0 against Flink 1.20.5 and 2.3.0, the README now lists those two versions as tested. It also documents the default endpoint as `http://localhost:8081`, matching `defaultEndpoint` in `config.go`, and links to the stable Flink metrics docs in both the README and `metadata.yaml`. It is a documentation-only change.

[open-telemetry/opentelemetry-collector-contrib PR 52485](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52485)

## Collector contrib names and docs got more consistent

### The Azure Data Explorer Exporter is now `azure_data_explorer`

After taking on active ownership of the Azure Data Explorer Exporter in October, I renamed its component type from `azuredataexplorer` to `azure_data_explorer`, following the Collector's `lower_snake_case` naming convention. The old type keeps working as a deprecated alias through `xexporter.WithDeprecatedTypeAlias`, so existing configurations still load.

The PR updates the docs and example configuration to the new name, regenerates the component metadata, tests and distribution report, and adds a deprecation changelog entry. It is part of issue #45339.

[open-telemetry/opentelemetry-collector-contrib PR 52822](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52822)

### The probabilistic sampler README has a Warnings section

The probabilistic sampler processor now declares warnings in `metadata.yaml` and has a `## Warnings` section in its README, following the pattern used by the transform processor. It claims Orphaned Telemetry and Other. The Other section covers keeping `hash_seed` the same across a collector tier, data refusal under `fail_closed`, threshold rounding from `sampling_precision`, and count bias from `sampling.priority`.

It does not claim Statefulness, because each sampling decision is made per item. It is part of issue #19172 and has no runtime changes.

[open-telemetry/opentelemetry-collector-contrib PR 51952](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/51952)

## Still in review

- [open-telemetry/opentelemetry-collector-contrib: Nominate me as a triager](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/53281)
- [open-telemetry/opentelemetry-collector-contrib: Support additional JVM garbage collectors in the Flink Metrics Receiver](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52832)
- [signalfx/splunk-otel-collector-chart: Document how to avoid duplicate Prometheus scraping in agent mode](https://github.com/signalfx/splunk-otel-collector-chart/pull/2742)
- [Appdynamics/process-monitoring-extension: Update dependencies to remediate reported vulnerabilities](https://github.com/Appdynamics/process-monitoring-extension/pull/25)
- [CiscoDevNet/appdynamics-charts: ENV variables fix in InfraViz](https://github.com/CiscoDevNet/appdynamics-charts/pull/36)

## Sources

- [Remove the stand-in API server EndpointSlice before the operator-restart collector step](https://github.com/open-telemetry/opentelemetry-operator/pull/5952)
- [Fix _link in target allocator /jobs/{job}/targets response](https://github.com/open-telemetry/opentelemetry-operator/pull/5924)
- [Generate a list of collector components with specific operator support](https://github.com/open-telemetry/opentelemetry-operator/pull/5850)
- [Record JVM GC metrics for both JobManager and TaskManager](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52450)
- [Update tested Flink versions and correct README configuration](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52485)
- [Rename the Azure Data Explorer Exporter component type to azure_data_explorer](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/52822)
- [Add Warnings section to the probabilistic sampler README](https://github.com/open-telemetry/opentelemetry-collector-contrib/pull/51952)

Disclosure: I work at Splunk, part of Cisco. This is my personal writing; the post isn't sponsored or reviewed by my employer.

---
_Drafted with AI assistance from the PRs themselves and reviewed by me._
