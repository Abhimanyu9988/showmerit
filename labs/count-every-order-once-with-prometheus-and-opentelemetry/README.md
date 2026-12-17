# Prometheus and OpenTelemetry side by side, each order counted once in Splunk

Read the write-up: [I Sold 200 Orders. My Dashboard Said 400.](https://showmerit.com/abhimanyu/articles/count-every-order-once-with-prometheus-and-opentelemetry/)

One Python service, `orders`, runs as two pods on EKS, one on each of two nodes, behind one Service. Each pod counts
every order two ways, as teams do while they move to OpenTelemetry:

- a Prometheus counter, `orders_created_total{run}` (prometheus-client 0.26.0), on `GET /metrics`, for a scrape job;
- zero-code OpenTelemetry (`opentelemetry-instrument`, 0.66b2), which records `http.server.request.duration` for every
  `POST /orders/<n>` and pushes it over OTLP to the Splunk OTel Collector agent on the pod's own node.

The agent is the Splunk OTel Collector chart 0.163.1, a DaemonSet with one agent per node, sending to Splunk
Observability Cloud. Only the agent's config differs between runs:

| Config | Runs | How the agent finds the orders pods |
| --- | --- | --- |
| `values-everywhere.yaml` | everywhere-1, everywhere-2 (`reproduce.sh`) | a `prometheus/orders` scrape job with Kubernetes pod discovery (`role: pod`, `namespaces: names: [demo]`), kept to `app=orders` by a relabel rule |
| `values-node.yaml` | node-1, node-2 (`fix.sh`) | the same job plus one field selector: `spec.nodeName=${env:K8S_NODE_NAME}` |
| `values-autodetect.yaml` | autodetect-1, autodetect-2 (`fix.sh`) | no job of our own: `autodetect.prometheus: true`, which scrapes pods with `prometheus.io/scrape: "true"` on the agent's node |

Both orders pods carry the `prometheus.io/scrape`, `prometheus.io/port` and `prometheus.io/path` annotations in every run.
Each run restarts both pods with a new `run` label (the lab's name plus the run), so counters start at 0 and every run's
series in Splunk are its own. Every scrape job runs every 10 s. Each run waits 25 s at 0, sends 20 s of open-loop load at
10 orders a second through the Service, then waits 22 s for two more scrapes and OTLP exports.

What is measured, per run:
- `orders_ok`: orders that succeeded, counted by the load.
- `pod_orders`: the orders the two pods counted themselves (their own counters, read in the pods).
- `pod_scrapers`: scraper-and-pod pairs, from each pod's own record of who read its `/metrics` (an IP with 2 or more
  scrapes counts). One scraper per pod gives 2.
- `splunk_prometheus_orders`: the Prometheus counter in Splunk for the run, the newest value of each series summed.
- `splunk_prometheus_series`: how many metric time series in Splunk hold that counter for the run.
- `splunk_series_per_pod_max`: the most series any one scrape target (a pod's IP and port, `service.instance.id`) has in
  Splunk (1 is one per pod).
- `splunk_dims_splitting_a_pod`: how many dimensions have different values between series of the same target (0 when
  each pod has one series). Their names and each series' values are printed with it.
- `splunk_otel_orders`: OpenTelemetry's own count of the same orders in Splunk (`http.server.request.duration_count` for
  `http.request.method` POST and `http.response.status_code` 200), pushed once over OTLP.

Every config change saves the agent's whole rendered ConfigMap to `config-<config>.yaml`, fails if it isn't the config
the run needs, and prints the scrape job, discovery and autodetect lines and each agent pod's node, and every
run prints how many scrapers each pod had before the load and, after it, each scraper IP with the node of the agent that
owns it.

`reproduce.sh` passes when both everywhere runs show 4 scraper-and-pod pairs (every agent scraped every pod) and
OpenTelemetry's count in Splunk matches the pods. What Splunk's Prometheus counter shows for them is measured, not gated:
the chart's `resource_detection` (override, eks detector) sets `host.name` and `host.id` per node, so series from two agents
are expected to differ in those dimensions and add up to about twice. `fix.sh` passes when, in all four node and autodetect runs, Splunk's Prometheus counter
equals what the pods counted, over 2 series with 1 a pod, with 2 scraper-and-pod pairs; OpenTelemetry's count matches in
all six runs; and the everywhere runs keep 4 scraper-and-pod pairs, which ties any extra count to its cause.

`check.sh` is the free check on a GitHub runner with Docker: the same app, packages and load, with two Collector
containers (contrib 0.165.0) that each scrape both pods, writing to a file. It shows the doubling and OpenTelemetry's
single count before AWS. Node scoping needs Kubernetes, so the rehearsal and the paid lab show that.

Run it yourself: two t3.large EKS nodes (Kubernetes 1.34), `helm`, `kubectl`, `jq`, and a Splunk Observability Cloud org
(`SPLUNK_REALM`, `SPLUNK_ACCESS_TOKEN`, `SPLUNK_API_TOKEN` with API read). Apply `main.tf`, then `bash reproduce.sh` and
`bash fix.sh`, then `bash cleanup.sh`. The lab is published with its article on showmerit.com.

Published location: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/count-every-order-once-with-prometheus-and-opentelemetry (with its article at https://showmerit.com/abhimanyu/articles/count-every-order-once-with-prometheus-and-opentelemetry/). The lab ran from the Abhimanyu9988.github.io pipeline, where it was first drafted under labs/count-every-order-once-with-prometheus-and-opentelemetry.


## How the runs are kept apart

Before each config change, `start_run` in `lib.sh` scales `orders-a` and `orders-b` to 0 and waits until their pods are
gone, then applies the new values with `helm upgrade`, then starts the pods again with the next run's label. So no run's
pods are ever scraped under two configs. (The free rehearsal on a small cluster showed why: without this step, the pods of
node-2 were still running when the agents switched to autodetect, and Splunk got a second series for them under the
autodetect job.)

## Background and sources

- Splunk OTel Collector chart 0.163.1, `templates/config/_otel-agent.tpl`: the agent's `k8s_observer` is configured with
  `node: ${K8S_NODE_NAME}`, so it watches only its own node's pods, and with `autodetect.prometheus: true` the agent's
  `receiver_creator` (`watch_observers: [k8s_observer]`) starts a `prometheus/autodetect` receiver for each pod matching
  `type == "pod" && annotations["prometheus.io/scrape"] == "true"`. The same template's `resource_detection` processor
  (`override: true`, eks detector) sets `host.name` and `host.id` per node.
- OpenTelemetry, "Kubernetes Cluster Observability" blueprint (opentelemetry.io/docs/guidance/blueprints/k8s-observability-blueprint):
  with DaemonSet Collectors scraping pods on their own node, each target is scraped by exactly one Collector replica.
- opentelemetry-collector-contrib issue 48546, "[receiver/prometheus] Implement leader election": running the Collector as
  a DaemonSet with the same Prometheus receiver config makes each instance scrape the same targets. Commenters discuss the
  Target Allocator, hashmod sharding and node-scoped pod discovery.
- OpenTelemetry Collector discussion 9998, "Otel collector deployment with multiple pods result in duplicate metrics": the
  same series appear once per Collector pod, differing only in the Collector that produced them; later replies report the
  same.
- Bindplane docs, "Kubernetes Prometheus Node" source (docs.bindplane.com/integrations/sources/kubernetes-prometheus-node):
  a node-scoped Prometheus source meant to run on every node and scrape only that node's pods, the same idea as the field
  selector here.
