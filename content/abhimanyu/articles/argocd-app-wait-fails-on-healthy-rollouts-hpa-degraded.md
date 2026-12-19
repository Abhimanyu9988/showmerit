---
title: '43 Seconds of "Degraded" on a Healthy Kubernetes Rollout: Argo CD 3.5.10 Shows It, Argo CD 3.4.16 Doesn''t'
description: 'Argo CD shows Degraded after a healthy rollout? The fix is in 3.5.12 and 3.6.6. Same app, 3 rollouts: 3.5.10 went Degraded in 3 of 3, 3.5.12 in 0 of 3.'
date: '2026-12-07'
linkedin_date: '2026-12-07'
author: Abhimanyu Bajaj
read_next: helm-4-3-3-external-schema-ref-fixes
tags:
- kubernetes
- argo-cd
- gitops
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/evidence
keep_share_image: true
laptop_text: Makes a throwaway kind cluster with metrics-server, installs Argo CD 3.4.16, 3.5.10 and 3.6.4 one after
  another, rolls the same Deployment three times on each, and deletes the cluster. Needs Docker, kind, kubectl, jq,
  curl and Python 3, and took about 40 minutes on a GitHub runner. No cloud account.
linkedin: 'My deploy finished. Kubernetes said 1 of 1 pods ready.

  Then Argo CD turned the app red: "Degraded".


  Kubernetes still said 1 of 1 ready. It stayed red for up to 43 seconds, then went green on its own.


  I rolled the same app three times on each of three Argo CD versions, in two separate runs. Both runs gave the same counts:

  → 3.4.16: Degraded in 0 of 3 rollouts

  → 3.5.10: Degraded in 3 of 3, for 13 to 43 seconds

  → 3.6.4: Degraded in every rollout I could count


  The reason is small. Right after a rollout, the autoscaler briefly reports it can''t read CPU metrics. Argo CD 3.4
  ignored that. 3.5 started calling it "Degraded".


  Why it matters: anything that reacts to "Degraded" (an alert, a chat message, a second health check) sees a
  red app while Kubernetes says the pods are ready. On a fresh install of 3.5.10, the "wait until healthy" check I used failed in 2 of 2 runs.


  The fix was merged upstream on 2 Dec. 3.5.10 and 3.6.4 don''t include it yet.


  Lab, numbers and a short video on autoscaling basics:

  https://showmerit.com/abhimanyu/articles/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/


  Have you seen a "Degraded" that fixed itself?


  I work at Splunk, part of Cisco. Views are my own.


  #Kubernetes #ArgoCD #GitOps #DevOps #showmerit'
---

You change one line, an image tag, and push. Argo CD syncs, the new pod comes up, the old one goes away, and the Deployment
says 1 of 1 ready. A few seconds later the app in Argo CD turns red: **Degraded**. Half a minute later it's green again, and
nobody touched anything.

I counted how often that happens. Same Deployment, same HorizontalPodAutoscaler (HPA), same image change, on three
Argo CD versions, three rollouts each, two separate runs. **Argo CD 3.4.16 never showed it. Argo CD 3.5.10 showed it in
every rollout, for 13 to 43 seconds.**

**The fix is out: upgrade to 3.5.12 or newer, or to 3.6.6 or newer.** On 17 December I ran the same lab on the fixed
releases, twice. 3.5.12, 3.5.13 and 3.6.7 went Degraded in none of their rollouts. 3.5.10, run next to them, still did
in all of its rollouts.

*Updated 17 December 2026: this article first said the fix was merged but not released. The first lab (3.4.16, 3.5.10,
3.6.4) is unchanged below; the [new runs](#the-fix-on-3512-3513-and-367) have their own section.*

That number is *not* downtime. The Deployment reported 1 of 1 pods ready in every Degraded sample. What turned red was
Argo CD's opinion of the HPA, while the HPA briefly reported that it couldn't get its CPU metric
(`FailedGetResourceMetric`).

**TL;DR**
- **Fixed in 3.5.12 and 3.6.6.** Tested on 3.5.12, 3.5.13 and 3.6.7: Degraded in 0 rollouts, in both runs. The app shows
  **Progressing** for those seconds instead.
- First lab: Argo CD **3.4.16**, **3.5.10** and **3.6.4** (tag commits dated 1 Dec 2026), Kubernetes 1.34.0 on kind,
  metrics-server 0.9.1, a 1-replica nginx Deployment with a CPU HPA.
- App went Degraded during a normal rollout: **0 of 3** on 3.4.16, **3 of 3** on 3.5.10, in **both runs**. On 3.6.4,
  in every rollout that could be counted (2 of 2, both runs; see below for the one that couldn't).
- The HPA said `ScalingActive=False / FailedGetResourceMetric` during **every** rollout on **every** version, 3.4.16
  included. Only 3.5.10 and 3.6.4 turned that into Degraded.
- `argocd app wait --health` passed after every 3.5.10 rollout (6 of 6). But on a *fresh install* of 3.5.10 it failed
  with "transitioned from Progressing to Degraded" in 2 of 2 runs. 3.4.16 installed Healthy in 2 of 2.
- Cause: a one-loop change in Argo CD's HPA health check in 3.5. Fix: [PR 31114](https://github.com/argoproj/argo-cd/pull/31114)
  (a 2-minute grace window), merged 2 Dec 2026 and cherry-picked to 3.5 and 3.6. It isn't in 3.5.10 or 3.6.4.

If you're new to autoscaling, here's a short explainer first: **[What is autoscaling? (YouTube Short)](https://youtube.com/shorts/fuxcOpLgE70)**.

## Why it matters

Degraded is a problem state in Argo CD, so alerting or pipeline logic set up to react to it would see it. In this lab, a normal
rollout of a small app with a CPU HPA kept it Degraded for 13 to 43 seconds. Any app whose HPA briefly reports
`FailedGetResourceMetric` after a rollout could do the same, and a notification on Degraded, or a pipeline that checks
health again after a deploy, would see it. On 3.5.10 a fresh install also failed `argocd app wait --health` in 2 of 2 runs.

I didn't test notifications or any specific CI tool. What I measured is the app's health status, about every 2 seconds.

## How the lab works

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/check.sh)
makes a kind cluster (Kubernetes 1.34.0) with metrics-server 0.9.1, so the HPA can read CPU.
[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/run.sh)
then does this for each Argo CD version:

1. Install Argo CD (core mode) and create an Application from [`app/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/app):
   one nginx Deployment (1 replica, readiness probe every 2 s) and an HPA (1 to 3 replicas, 80% CPU).
2. Sync it and run `argocd app wait --health --timeout 300`.
3. Three rollouts, switching the image between `nginx:1.28.0-alpine` and `nginx:1.27.5-alpine`. Each one: sync, wait
   until Argo CD has seen the rollout start, run `argocd app wait --health --timeout 240`, then keep watching for 75 s.
4. A watcher records the app's health, the HPA's `ScalingActive` condition and the Deployment's ready pods about every 2 s (2.2 s in practice).

GitHub Actions ran the whole thing twice, on two separate runners ([run 47402489921](https://github.com/Abhimanyu9988/showmerit/actions/runs/47402489921)).

## What the runs counted

![The summary from run 1: v3.4.16 app Degraded during 0 of 3 rollouts, v3.5.10 3 of 3. The raw summary counts v3.6.4 as 3 of 3 including its first rollout, which was really the unfinished install; the table below counts 2 of 2](/abhimanyu/articles/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/summary.png)

| | 3.4.16 | 3.5.10 | 3.6.4 (rollouts 2 and 3) |
| --- | --- | --- | --- |
| App went Degraded during a rollout | 0 of 3, 0 of 3 | 3 of 3, 3 of 3 | 2 of 2, 2 of 2 |
| How long, first to last Degraded sample | - | run 1: 28.3, 28.3, 13.1 s; run 2: 42.8, 12.9, 12.9 s | run 1: 13.0, 28.3 s; run 2: 12.9, 27.9 s |
| HPA `ScalingActive=False` during the rollout | 3 of 3, 3 of 3 | 3 of 3, 3 of 3 | 2 of 2, 2 of 2 |
| `argocd app wait --health` after a rollout | passed 3 of 3, 3 of 3 | passed 3 of 3, 3 of 3 | passed 2 of 2, 2 of 2 |
| First install, `argocd app wait --health` | Healthy, 2 of 2 | failed: "Progressing to Degraded", 2 of 2 | didn't sync in 300 s, 2 of 2 |

Here is one rollout on 3.5.10, row by row. The rollout itself is over in about 2 seconds (`Progressing`, `1/2`, then
`Healthy`, `1/1`). Then the HPA reports `FailedGetResourceMetric` for a moment, and Argo CD shows the app as Degraded for 14 samples in a row,
while the Deployment says `1/1` the whole time:

![timeline-v3.5.10-app.tsv from run 1: Healthy, Progressing 1/2, Healthy, then 14 rows of Degraded with False/FailedGetResourceMetric and 1/1 ready, then Healthy again](/abhimanyu/articles/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/timeline.png)

On 3.4.16 the HPA did exactly the same thing, `False/FailedGetResourceMetric` for 11 to 43 seconds per rollout, and the
app stayed Healthy throughout.

`argocd app wait --health` passed on 3.5.10 because it returned at the moment the rollout finished and the app was
briefly Healthy. The Degraded window came right after it. On a first install there's no such moment: the HPA starts out
unable to read its CPU metric, so the wait sees Degraded and fails. The [first-sync file](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/evidence/run1/first-sync-v3.5.10-app.txt)
shows it: Deployment Healthy, HorizontalPodAutoscaler Degraded.

## Why 3.5 is different: one loop became two

In this lab, the HPA reported its conditions in this order: `AbleToScale`, `ScalingActive`, `ScalingLimited`. Argo CD's
health check for an HPA ([`health_hpa.go`](https://github.com/argoproj/argo-cd/blob/v3.5.10/gitops-engine/pkg/health/health_hpa.go))
walks that list.

![Argo CD v3.4.16 checkConditions returns Healthy at the first healthy condition inside the same loop; v3.5.10 first loops over every condition looking for a degraded one, then loops again for a healthy one](/abhimanyu/articles/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/code.png)

- **3.4.16:** one loop. The first condition, `AbleToScale=True`, counts as healthy, so it returns **Healthy** and never
  looks at `ScalingActive`.
- **3.5.10:** two loops. The first checks *every* condition for a degraded reason, so `ScalingActive=False /
  FailedGetResourceMetric` wins and it returns **Degraded**. [3.5.0](https://github.com/argoproj/argo-cd/blob/v3.5.0/gitops-engine/pkg/health/health_hpa.go) already has the two loops, and so does [3.6.4](https://github.com/argoproj/argo-cd/blob/v3.6.4/gitops-engine/pkg/health/health_hpa.go).

`FailedGetResourceMetric` is a real problem when it lasts, for example when metrics-server is down. Right after a
rollout it most likely means the new pod doesn't have a CPU reading yet (the lab didn't save the HPA's message, so this
part isn't proven here). 3.5 treats both the same.

## The fix upstream

[PR 31114](https://github.com/argoproj/argo-cd/pull/31114), "fix(health): grace window for transient HPA metric failures"
(for issue [31044](https://github.com/argoproj/argo-cd/issues/31044)), was merged on 2 Dec 2026. An HPA with a
`FailedGet…Metric` reason now shows **Progressing** for the first 2 minutes after the condition changed, and only then
**Degraded**. It was cherry-picked to 3.6 (PR 31434) and to 3.5 (PR 31435).

The v3.5.10 and v3.6.4 tags point to commits dated 1 Dec, a day before the merge, so neither has it. I read `health_hpa.go`
at every later tag: 3.5.11, 3.5.12 and 3.5.13 have the 2-minute window, and so do 3.6.5, 3.6.6 and 3.6.7
([list](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/evidence/fixed-releases-2026-12-17/run1/fix-in-tags.tsv)).
The Argo CD maintainers name **3.5.12 and 3.6.6** as the first *published releases* with it; 3.5.11 and 3.6.5 are source tags
([PR 31730](https://github.com/argoproj/argo-cd/pull/31730)).

## The fix on 3.5.12, 3.5.13 and 3.6.7

Same cluster setup, same app, same three rollouts, on two new GitHub runners on 17 December 2026
([run 50047254820](https://github.com/Abhimanyu9988/showmerit/actions/runs/50047254820)). 3.5.10 ran first, to check that the
problem still shows up.

| | 3.5.10 | 3.5.12 | 3.5.13 | 3.6.7 (rollouts 2 and 3) |
| --- | --- | --- | --- | --- |
| App went Degraded during a rollout | 3 of 3, 3 of 3 | 0 of 3, 0 of 3 | 0 of 3, 0 of 3 | 0 of 2, 0 of 2 |
| HPA `ScalingActive=False` during the rollout | 3 of 3, 3 of 3 | 3 of 3, 3 of 3 | 3 of 3, 3 of 3 | 2 of 2, 2 of 2 |
| What Argo CD showed in those seconds | Degraded, 13 to 28 s | Progressing, 13 to 28 s | Progressing, 13 to 43 s | Progressing, 13 to 28 s |
| `argocd app wait --health` after a rollout | passed 3 of 3, 3 of 3 | passed 3 of 3, 3 of 3 | passed 3 of 3, 3 of 3 | passed 2 of 2, 2 of 2 |
| First install, `argocd app wait --health` | failed: "Progressing to Degraded", 2 of 2 | Healthy, 2 of 2 | Healthy, 2 of 2 | didn't sync in 300 s, 2 of 2 |

Two things to know before you upgrade:

- **The HPA still can't read its metric for a moment.** The fix changes what Argo CD calls it. The app still leaves Healthy
  for 13 to 43 seconds after a rollout, now as Progressing. A check that insists on Healthy has to wait that long.
- **A metric that stays broken still turns the app Degraded,** after 2 minutes. That's how the code reads; I didn't break
  metrics-server to time it.

## What you can do now

- **Upgrade.** 3.5.12 or newer, or 3.6.6 or newer. On 17 December the newest tags were 3.5.13 and 3.6.7, and neither went Degraded
  during a rollout here.
- **Can't upgrade yet, and you alert on Degraded?** Only alert when an app stays Degraded for more than 2 minutes, the same
  window the upstream fix uses. In this lab no Degraded window lasted longer than 43 seconds, across all four configs (the longest outside 3.5.10 was 30.1 s). (Not tested with Argo CD
  Notifications here.)
- **Know what your deploy gate sees.** `argocd app wait --health` passed after every 3.5.10 rollout but failed on every
  3.5.10 first install. A second health check run a few seconds after the first can land in the Degraded window.
- **3.4.16 didn't show it** in 6 of 6 rollouts, if you're deciding when to move to 3.5.

## Why does Argo CD show Degraded after a healthy rollout?

In this lab it was the HPA. Right after a rollout the HPA reported `ScalingActive=False / FailedGetResourceMetric` for a moment. Argo CD 3.5.10 turned that into Degraded for 13 to 43 seconds while the Deployment said 1 of 1 pods ready. Argo CD 3.4.16 saw the same HPA report and stayed Healthy.

## Which Argo CD version fixes the HPA Degraded status?

3.5.12 and 3.6.6 are the first published releases with the fix. In this lab 3.5.12, 3.5.13 and 3.6.7 never went Degraded during a rollout; they showed Progressing for 13 to 43 seconds instead.

## How long should an Argo CD app stay Degraded before I alert on it?

More than 2 minutes, the same window the upstream fix uses. No Degraded window in this lab lasted longer than 43 seconds. I didn't test that with Argo CD Notifications.

## Does argocd app wait fail because of a Degraded HPA?

It depends on when it runs. On 3.5.10, `argocd app wait --health` passed after 6 of 6 rollouts, and on a fresh install it failed in 2 of 2 runs with "transitioned from Progressing to Degraded". On 3.5.12 and 3.5.13 the fresh install passed in 2 of 2 runs.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded
bash check.sh
```

Needs Docker, kind, kubectl, jq, curl and Python 3. Your results land in `evidence/local/`: `run.log`, `results.tsv` and one
`timeline-<config>.tsv` per version. To test only one version: `CONFIGS="v3.5.10:app" bash check.sh`.
For the 17 December runs: `CONFIGS="v3.5.10:app v3.5.12:app v3.5.13:app v3.6.7:app" bash check.sh`. `bash fix-in-tags.sh` lists
which tags have the fix, without a cluster.

## What I didn't get a clean answer on

- **The first rollout on 3.6.4.** In both runs, the first sync on 3.6.4 left the app OutOfSync and Missing after 300 s
  ([first-sync file](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/evidence/run1/first-sync-v3.6.4-app.txt)).
  The first "rollout" was really the install, and that's the one where `argocd app wait` failed. I left it out of the
  3.6.4 counts. 3.6.7 did the same in both of its runs, so I left out its first rollout too. Why the first sync doesn't
  finish is still open.
- **`minReadySeconds: 60` as a workaround.** The lab also ran a fourth config with it. Its rollouts 2 and 3 show no
  Degraded, but the watcher never saw a second pod (`x/2`), which a 60-second rollout would show. So those rollouts
  most likely didn't change the Deployment at all, and the config says nothing either way.
- More than one replica, other metric types (memory, custom or external metrics), or a real cluster with real load.
- Argo CD Notifications, Argo Rollouts, or any CI tool's behaviour.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/run.sh)
- [`fix-in-tags.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/fix-in-tags.sh)
- [`kind.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/kind.yaml)
- [`app/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/app) and
  [`app-minready/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/app-minready)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/evidence): the raw output of the first two runs, and
  [`fixed-releases-2026-12-17/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/evidence/fixed-releases-2026-12-17): the two runs on the fixed releases

## Sources

- [argoproj/argo-cd PR 31114: grace window for transient HPA metric failures](https://github.com/argoproj/argo-cd/pull/31114)
- [argoproj/argo-cd issue 31044](https://github.com/argoproj/argo-cd/issues/31044)
- [argoproj/argo-cd PR 31730: which releases have the grace window](https://github.com/argoproj/argo-cd/pull/31730)
- [`health_hpa.go` in Argo CD v3.4.16](https://github.com/argoproj/argo-cd/blob/v3.4.16/gitops-engine/pkg/health/health_hpa.go) and [v3.5.10](https://github.com/argoproj/argo-cd/blob/v3.5.10/gitops-engine/pkg/health/health_hpa.go)
- [Kubernetes: Horizontal Pod Autoscaling](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/)
- [metrics-server](https://github.com/kubernetes-sigs/metrics-server)

---
_I reproduced this on GitHub-hosted runners, twice per lab. The lab code and raw output are in the repo. Drafted with AI assistance and reviewed by me._
