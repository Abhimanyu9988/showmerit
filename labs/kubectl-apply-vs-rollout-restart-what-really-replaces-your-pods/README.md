# kubectl apply vs kubectl rollout restart: which changes replace your pods

Read the write-up: [kubectl apply vs kubectl rollout restart: 9 Steps on One Kubernetes Deployment, 5 Replaced Every Pod](https://showmerit.com/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/)

A no-cloud lab. It runs on a throwaway [kind](https://kind.sigs.k8s.io/) cluster (Kubernetes 1.34.0, kubectl 1.34.1)
and answers three questions with counts instead of opinions:

1. Which `kubectl apply` changes start a rollout (new ReplicaSet, every pod replaced), and which update the
   Deployment without touching a single pod?
2. When another tool patches your Deployment in place (here, a stand-in "agent installer" that adds an init container,
   a volume, two env vars and an annotation), what survives your next `kubectl apply` of the unchanged Git file?
3. What does `kubectl rollout restart` change, and what does it leave as it was?

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods
bash check.sh     # creates kind cluster "apply-lab", runs run.sh, deletes the cluster
```

Needs Docker, kind, kubectl and jq. About 2.5 minutes on a GitHub runner (47 s for the cluster, 1 min 47 s for the
steps). `run.sh` alone runs against whatever cluster your current kubectl context points at, in namespace `apply-lab`.

## What the files are

| File | What |
| --- | --- |
| `steps/01-start.yaml` | The Deployment "in Git": `orders-api`, 3 replicas, busybox 1.36.1, `JAVA_TOOL_OPTIONS=-Xmx256m`, env from ConfigMap `orders-config` |
| `steps/02-team-annotation.yaml` | Same, plus `team: payments` on the Deployment's own metadata |
| `steps/03-image-1.37.yaml` | Same, image moved to busybox 1.37.0 |
| `steps/04-config-checksum.yaml` | Same, plus `checksum/config` under `spec.template.metadata` (first 16 hex chars of the sha256 of `k8s/configmap-v2.yaml`; `run.sh` prints both) |
| `k8s/configmap-v1.yaml`, `k8s/configmap-v2.yaml` | `APP_COLOR: blue`, then `green` |
| `k8s/injector-patch.yaml` | The stand-in agent installer's strategic merge patch, applied with `--field-manager agent-injector` |
| `k8s/scale-demo.yaml` | A Deployment with no `replicas` field, for the `kubectl scale` test |
| `k8s/ssa-demo.yaml` | The same patch-then-apply test with `kubectl apply --server-side` |
| `kind.yaml` | One-node kind cluster |
| `run.sh` | Every step, and what it reads after each one |
| `check.sh` | Cluster in, `run.sh`, cluster out |

The agent installer is a stand-in so the lab needs no vendor account: its init container writes a placeholder
`/agent/agent.jar`, and nothing runs a JVM. What the lab measures is the Kubernetes side: which fields survive and which
changes replace pods.

## What is read after every step

`run.sh` waits for `kubectl rollout status` and for exactly 3 running, non-terminating pods, then records:

| Column in `results.tsv` | What |
| --- | --- |
| `kubectl_said` | kubectl's own output (`created`, `unchanged`, `configured`, `patched`, `restarted`) |
| `template_hash_before` / `_after` | `pod-template-hash` of the ReplicaSet that owns the pods |
| `generation_before` / `_after` | the Deployment's `metadata.generation` |
| `pods_replaced` | how many of the 3 pod names from before the step are gone after it |
| `replicasets_with_pods` | ReplicaSets with running pods once the step settled |
| `spec_JAVA_TOOL_OPTIONS`, `spec__JAVA_OPTIONS`, `spec_init_containers` | read from the Deployment's pod template |
| `deployment_annotation_agent_state` | `example.com/agent-state` on the Deployment's own metadata |
| `template_restartedAt` | `kubectl.kubernetes.io/restartedAt` under `spec.template.metadata` |
| `pod_env` | what a running pod's shell sees: both env vars, `APP_COLOR`, and whether `/agent/agent.jar` exists |

Before step 5 it saves `kubectl diff -f steps/03-image-1.37.yaml` (`diff-before-step5.txt`).

## Evidence

`evidence/run1` and `evidence/run2` are two separate runs on two GitHub-hosted runners, each with its own new cluster
(workflow `lab-kind.yml`, run 47371051243, 4 Dec 2026). Their `results.tsv` files are identical, byte for byte
(both runs reached the restart in the same second, so even the `restartedAt` value matched); the pod names in `run.log`
differ.

Two more runs went through `check.sh` exactly as a reader would (cluster in, steps, cluster out; run 47372888144).
Every count and field matched `evidence/run1/results.tsv`; only the `restartedAt` time, and so the template hashes from
step 6 on, differed. Run 47372584408 also matched, but its job is marked failed: its print step tried to `cat` the
`run1/` folder after this evidence was committed (fixed in `lab-kind.yml`).
