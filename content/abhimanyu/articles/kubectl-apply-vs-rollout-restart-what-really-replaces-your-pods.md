---
title: 'kubectl apply vs kubectl rollout restart: 9 Steps on One Kubernetes Deployment, 5 Replaced Every Pod'
description: 'kubectl apply vs rollout restart on one Kubernetes Deployment: 5 of 9 steps replaced all 3 pods, each time because the pod template changed.'
date: '2026-12-04'
linkedin_date: '2026-12-04'
author: Abhimanyu Bajaj
read_next: argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded
tags:
- kubernetes
- gitops
- devops
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/evidence
keep_share_image: true
laptop_text: Creates a throwaway kind cluster, runs every step and deletes the cluster. Free, needs Docker, kind, kubectl
  and jq, and took about 2.5 minutes on a GitHub runner. No cloud account.
linkedin: 'I ran kubectl apply on a file nobody had touched.

  All 3 pods restarted, and the -javaagent flag in JAVA_TOOL_OPTIONS was gone.


  A tool had patched my Deployment to add a Java agent: an init container, a volume, and -javaagent appended to
  JAVA_TOOL_OPTIONS. My Git file sets JAVA_TOOL_OPTIONS too, so the next apply put Git''s value back.


  I ran 9 steps on one Deployment in a throwaway Kubernetes 1.34 cluster and counted which ones replaced pods.


  What I saw:

  → 5 of the 9 replaced all 3 pods: each time the pod template changed, and only then.

  → An annotation on the Deployment, the same file applied twice, a ConfigMap change: 0 pods replaced. The pods kept the
  old ConfigMap value.

  → The tool''s init container, volume and own env var survived the apply. Only the variable Git also declares was reset.

  → kubectl rollout restart replaced 3 of 3 pods, and JAVA_TOOL_OPTIONS still had no -javaagent. A restart re-runs the
  spec; it doesn''t fix it.

  → kubectl diff showed that one line before I applied.


  What I took away:

  → Keep settings another tool owns out of your Git files.

  → Run kubectl diff before kubectl apply.

  → To roll pods on a ConfigMap change, put its checksum in the pod template.


  One command reruns it on your laptop, no cloud account:

  https://showmerit.com/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/


  Has an apply ever undone something you didn''t know was there?


  I work at Splunk, part of Cisco. Views are my own.


  #Kubernetes #DevOps #GitOps #showmerit'
---

`kubectl apply` updates the Deployment object; it does not restart pods by itself. On a throwaway Kubernetes 1.34
cluster I ran 9 steps on one Deployment after creating it, and 5 of them replaced all 3 pods: each time the pod
template (`spec.template`) changed, and only then. An annotation on the Deployment's own metadata, the same file applied
again and a ConfigMap change replaced 0 of 3.

The surprise was an apply of a Git file nobody had edited. A stand-in agent installer had patched the Deployment in place:
an init container, a volume, a new env var, and `-javaagent` appended to `JAVA_TOOL_OPTIONS`, which the Git file also
sets. Re-applying the unchanged file put Git's value back, which changed the template, so all 3 pods were replaced and
came up without `-javaagent` in `JAVA_TOOL_OPTIONS`. Everything else the installer added stayed. `kubectl diff` showed exactly that one line before
the apply.

**TL;DR**
- Pods are replaced when `spec.template` changes, whoever changes it: your apply, another tool's patch, or `kubectl rollout restart`.
- `kubectl apply` keeps fields another writer added that your file never declared, and resets fields your file declares.
- `kubectl rollout restart` replaces every pod with the same spec. It fixed nothing here.
- A ConfigMap change never rolled pods; a checksum annotation in the pod template did.

New to this? Here's a one-minute explainer first: **[When does kubectl apply restart pods? (YouTube Short)](https://youtube.com/shorts/cOX0hNDJz7k)**.
Or read the plain-words page on [how to update a pod in Kubernetes](https://showmerit.com/explained/when-does-kubectl-apply-restart-pods/).

## How the lab works

One kind cluster (Kubernetes 1.34.0, kubectl 1.34.1), one Deployment `orders-api` with 3 replicas, run by
[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/run.sh).
After every step it waits for the rollout and for exactly 3 running pods, then records kubectl's own words, the
`pod-template-hash` of the ReplicaSet that owns the pods, how many of the 3 pod names from before are gone, what the
Deployment's template says, and what a running pod's shell sees.

The "agent installer" is a [strategic merge patch](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/k8s/injector-patch.yaml)
applied with `--field-manager agent-injector`, the way a tool that edits Deployments in place would. Its init container
writes a placeholder `/agent/agent.jar`; no JVM runs. What the lab measures is the Kubernetes side.

I ran it twice, on two GitHub-hosted runners with a new cluster each (run 47371051243). The two `results.tsv` files are
identical, byte for byte. Two more runs through `check.sh`, the one command below, gave the same counts and fields
(run 47372888144); only the restart time, and so the later template hashes, differed.

![The lab's results.tsv as GitHub shows it: one row per step, with kubectl's output, template hash before and after, and pods replaced](/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/results-table.png)

## 9 steps, 5 rollouts

| Step | What I did | kubectl said | Template hash changed? | Pods replaced |
| --- | --- | --- | --- | --- |
| 0 | First apply of the Git file (busybox 1.36.1) | created | new | (3 created) |
| 1 | Same file again | unchanged | no | 0 of 3 |
| 2 | `team: payments` on the Deployment's own metadata | configured | no | 0 of 3 |
| 3 | Image to busybox 1.37.0 | configured | yes | 3 of 3 |
| 4 | Agent installer patches the Deployment | patched | yes | 3 of 3 |
| 5 | Same Git file as step 3, applied again | configured | yes | 3 of 3 |
| 6 | `kubectl rollout restart` | restarted | yes | 3 of 3 |
| 7 | Same Git file again, after the restart | configured | no | 0 of 3 |
| 8 | ConfigMap `APP_COLOR` blue to green | configured | no | 0 of 3 |
| 9 | `checksum/config` under `spec.template.metadata` | configured | yes | 3 of 3 |

The template hash and the pod count moved together in every step. Step 2 shows the other side: the Deployment's
`generation` went from 1 to 2, the object changed, and the same 3 pods kept running.

Step 7 is worth a second look. kubectl said `configured`, yet `generation` stayed at 6 and no pod was replaced, so
`configured` alone doesn't tell you whether pods will roll. The template hash does.

## Why the unchanged file replaced every pod

Client-side `kubectl apply` works out its patch from three things: your file, the live object, and the
`kubectl.kubernetes.io/last-applied-configuration` annotation, a copy of the file you applied last time. Fields that
differ from your file are set back to your file's value; fields your file never declared, and that aren't in the
last-applied copy, are left alone. Lists such as containers and env vars are matched by `name`
([Kubernetes docs](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/declarative-config/)).

Before step 5, `kubectl diff -f steps/03-image-1.37.yaml` found one change in the pod spec:

```text
         - name: JAVA_TOOL_OPTIONS
-          value: -Xmx256m -javaagent:/agent/agent.jar
+          value: -Xmx256m
         - name: _JAVA_OPTIONS
           value: -javaagent:/agent/agent.jar
```

![The lab's run.log on GitHub: the kubectl diff preview, then step 5 with pods replaced: 3 of 3 and JAVA_TOOL_OPTIONS back to -Xmx256m while _JAVA_OPTIONS, the init container and the annotation stay](/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/run-log-step5.png)

After the apply, this is what was left of the installer's work:

| What the installer added | In the Git file? | After step 5 |
| --- | --- | --- |
| `-javaagent` appended to `JAVA_TOOL_OPTIONS` | yes, as `-Xmx256m` | reset to `-Xmx256m` |
| `_JAVA_OPTIONS=-javaagent:/agent/agent.jar` | no | kept |
| init container `agent-init` | no | kept |
| volume and mount at `/agent` | no | kept (the new pods still had `/agent/agent.jar`) |
| `example.com/agent-state: instrumented` on the Deployment | no | kept |

So the Deployment still carried every sign of being set up, including an annotation saying so, while
`JAVA_TOOL_OPTIONS` had lost its flag. In this lab the installer had also set `_JAVA_OPTIONS`, which survived; an
installer that relied on `JAVA_TOOL_OPTIONS` alone would have been left with no flag at all, and any tool that trusts
the annotation would still see a finished job.

## What kubectl rollout restart did

Step 6 set `kubectl.kubernetes.io/restartedAt` under `spec.template.metadata`, a template change, so all 3 pods were
replaced. The new pods still had `JAVA_TOOL_OPTIONS=-Xmx256m`: a restart re-creates pods from the spec as it is. The
annotation on the Deployment's own metadata wasn't touched.

A new pod also starts without anything the old one held only in memory. In another lab I deleted an OpenTelemetry
Collector pod during an outage and counted
[what its in-memory queue lost, and what a queue on disk kept](https://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/).

At step 7 the Git file was applied again. It never declared `restartedAt`, so the value stayed, and no pod moved.

## kubectl scale and a file without replicas

A second Deployment had no `replicas` field in its file. The first apply gave it 1 pod. `kubectl scale --replicas=3`
made it 3. Re-applying the file printed `unchanged`, `spec.replicas` stayed at 3, and the first pod was still running.
A field your file never declared belongs to whoever set it.

## ConfigMaps don't roll pods. A checksum does

At step 8 the ConfigMap the pods read with `envFrom` changed from `blue` to `green`. No pod was replaced, and the running
pod still printed `APP_COLOR=blue`: env vars are read when the container starts.

Step 9 added one annotation to the pod template, the first 16 hex characters of the new ConfigMap file's sha256:

```yaml
  template:
    metadata:
      annotations:
        checksum/config: "f65509cc68719d10"
```

That changed the template, all 3 pods were replaced, and the new pods printed `APP_COLOR=green`. Helm charts often do
this with a `checksum/config` annotation computed from the ConfigMap template
([Helm docs](https://helm.sh/docs/howto/charts_tips_and_tricks/#automatically-roll-deployments)).

## The same test with server-side apply

A third Deployment was applied with `kubectl apply --server-side --field-manager gitops`, patched by the same installer,
then applied again. This time kubectl refused and exited 1:

```text
error: Apply failed with 1 conflict: conflict with "agent-injector" using apps/v1: .spec.template.spec.containers[name="app"].env[name="JAVA_TOOL_OPTIONS"].value
```

Server-side apply tracks which manager owns each field, so it named the exact field and stopped instead of quietly
resetting it. With `--force-conflicts`, `JAVA_TOOL_OPTIONS` went back to `-Xmx256m`, and `_JAVA_OPTIONS`, the init
container and the annotation stayed, the same end state as client-side apply. Argo CD's `ServerSideApply=true` sync
option runs `kubectl apply --server-side --force-conflicts`, and its default is client-side `kubectl apply`
([Argo CD sync options](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/)). I didn't run Argo CD in this
lab.

## What is the difference between kubectl replace and kubectl apply?

`kubectl replace` swaps the live spec for the one in your file, so anything missing from the file is dropped
([Kubernetes docs](https://kubernetes.io/docs/concepts/overview/working-with-objects/object-management/)). `kubectl apply`
keeps fields your file never declared: in this lab the installer's init container, volume and `_JAVA_OPTIONS` survived it. I didn't
run `kubectl replace` here.

## Does kubectl apply update running pods?

It updates the Deployment, and the pods are replaced only when the pod template changed. In this lab a new image replaced
all 3 pods. The same file applied twice in a row, or a new annotation on the Deployment itself, replaced none.

## Does kubectl rollout restart pick up changes from my file?

No. It replaces the pods using the spec that's already in the cluster. In this lab all 3 pods were new and
still had `JAVA_TOOL_OPTIONS=-Xmx256m`, the value the live spec had before the restart. To bring in a change from your file,
use `kubectl apply`.

## What to take from it

- **Keep settings another tool owns out of your Git files.** In the lab, the variable Git didn't declare (`_JAVA_OPTIONS`) survived every apply; the one Git declared was reset each time.
- **Preview with `kubectl diff`.** It showed the one line that would reset the agent, before anything changed.
- **Read the template hash, not kubectl's verb.** `configured` appeared on applies that replaced 3 pods and on ones that replaced none.
- **Roll pods for config changes from Git.** A checksum annotation in the pod template did it in one apply, with the reason in the file.
- **Restart when the spec is right, not to fix it.** `kubectl rollout restart` replaced every pod and changed nothing else.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods
bash check.sh   # kind cluster in, every step, cluster out
```

Needs Docker, kind, kubectl and jq. On a GitHub runner the cluster took 47 s and the steps 1 min 47 s. Your results land
in `evidence/local/`. `run.sh` alone runs against your current kubectl context, in namespace `apply-lab`.

## What I didn't test

- `kubectl replace`: what I say about it comes from the Kubernetes docs.
- A real agent or JVM: the installer is a stand-in patch, and nothing reads `JAVA_TOOL_OPTIONS`.
- Argo CD or any other GitOps tool: only `kubectl apply`, client-side and server-side.
- Rollouts that stall or overlap: every step here finished with one ReplicaSet holding the pods.
- Mutating admission webhooks, which change pods as they are created rather than the Deployment.

## Every file in this lab

Everything above runs from these files. Open any of them to copy it, or clone the repo as shown:

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/run.sh)
- [`kind.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/kind.yaml)
- [`steps/01-start.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/steps/01-start.yaml)
- [`steps/02-team-annotation.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/steps/02-team-annotation.yaml)
- [`steps/03-image-1.37.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/steps/03-image-1.37.yaml)
- [`steps/04-config-checksum.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/steps/04-config-checksum.yaml)
- [`k8s/configmap-v1.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/k8s/configmap-v1.yaml)
- [`k8s/configmap-v2.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/k8s/configmap-v2.yaml)
- [`k8s/injector-patch.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/k8s/injector-patch.yaml)
- [`k8s/scale-demo.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/k8s/scale-demo.yaml)
- [`k8s/ssa-demo.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/k8s/ssa-demo.yaml)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/evidence): the raw output of both runs

## Sources

- [Kubernetes: object management, including `kubectl replace`](https://kubernetes.io/docs/concepts/overview/working-with-objects/object-management/)
- [Kubernetes: declarative management of objects using configuration files](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/declarative-config/)
- [Kubernetes: Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
- [Kubernetes: server-side apply conflicts](https://kubernetes.io/docs/reference/using-api/server-side-apply/#conflicts)
- [Argo CD sync options](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/)
- [Helm: automatically roll deployments](https://helm.sh/docs/howto/charts_tips_and_tricks/#automatically-roll-deployments)

---
_I reproduced this on a throwaway kind cluster, twice. The lab code and raw output are in the repo. Drafted with AI assistance and reviewed by me._
