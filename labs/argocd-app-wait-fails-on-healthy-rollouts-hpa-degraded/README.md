# Argo CD app health vs a CPU HPA during normal rollouts: 3.4.16, 3.5.10, 3.6.4

Article: https://showmerit.com/abhimanyu/articles/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/

## What it does
`check.sh` makes a kind cluster (Kubernetes 1.34.0, kubectl 1.34.1) with metrics-server v0.9.1, then `run.sh` runs four
configs one after another: Argo CD v3.4.16, v3.5.10 and v3.6.4 with `app/`, and v3.6.4 with `app-minready/`
(`minReadySeconds: 60`). `app/` is one nginx Deployment (1 replica, readiness probe every 2 s) and an HPA
(autoscaling/v2, minReplicas 1, maxReplicas 3, CPU averageUtilization 80). Per config: install Argo CD (core mode), create
the Application, `argocd app sync`, `argocd app wait --health --timeout 300` (the "first sync"), then 3 rollouts switching
the image between nginx:1.28.0-alpine and nginx:1.27.5-alpine. Each rollout: sync, wait until Argo CD's health leaves
Healthy (up to 30 s), `argocd app wait --health --timeout 240`, then watch 75 s more. A watcher writes
`t, app_health, hpa ScalingActive status/reason, deployment readyReplicas/replicas` every ~2.2 s to `timeline-<config>.tsv`.

GitHub Actions workflow `lab-kind.yml` ran it twice on two separate runners: run 47402489921 (commit e524c70), evidence in
`evidence/run1` and `evidence/run2` (`ci.txt` has the run id).

## Results (both runs gave the same counts; from run.log SUMMARY and timeline-*.tsv)
| config | app Degraded during a rollout | Degraded window, first to last sample (s) | HPA ScalingActive=False/FailedGetResourceMetric | argocd app wait after rollout | first sync |
| --- | --- | --- | --- | --- | --- |
| v3.4.16 app | 0 of 3, 0 of 3 | none | 3 of 3, 3 of 3 (run1 10.9, 13.0, 13.1 s; run2 42.9, 12.9, 12.9 s) | exit 0, 6 of 6 | Synced Healthy, 2 of 2 |
| v3.5.10 app | 3 of 3, 3 of 3 | run1 28.3, 28.3, 13.1; run2 42.8, 12.9, 12.9 | 3 of 3, 3 of 3 (same windows) | exit 0, 6 of 6 | `argocd app wait` fatal "application 'web' health state has transitioned from Progressing to Degraded", 2 of 2; first-sync file: Deployment Healthy, HorizontalPodAutoscaler Degraded |
| v3.6.4 app | 3 of 3, 3 of 3 (raw); rollouts 2-3: 2 of 2, 2 of 2 | rollout 1: 26.1 / 27.9; rollouts 2-3: run1 13.0, 28.3; run2 12.9, 27.9 | 3 of 3, 3 of 3 | rollout 1 exit 20 (Progressing to Degraded), rollouts 2-3 exit 0 | timed out (300s) waiting for app "web" match desired state, 2 of 2; app OutOfSync / Missing |
| v3.6.4 app-minready | 1 of 3, 1 of 3 | rollout 1 only: run1 28.2, run2 30.1 | rollout 1 only | rollout 1 exit 20, rollouts 2-3 exit 0 after 33.8 / 33.4 s | timed out (300s), 2 of 2 |

During every Degraded sample the Deployment showed readyReplicas/replicas = 1/1. The HPA condition order in this lab is
AbleToScale, ScalingActive, ScalingLimited (run.log, "HPA before rollouts").

Inconclusive: in `app-minready`, rollouts 2 and 3 never show replicas=2 (`x/2`) in the timeline, which a rollout held for
60 s by minReadySeconds would show, so those rollouts most likely did not change the Deployment. On v3.6.4 the first sync
didn't finish, so its rollout 1 was really the install; the article counts v3.6.4 on rollouts 2 and 3 only.

## One rollout, row by row (evidence/run1/timeline-v3.5.10-app.tsv, rollout 1, verbatim)
Progressing with 1/2 for one sample, Healthy, then 14 consecutive Degraded samples with the HPA at False/FailedGetResourceMetric while the Deployment stays 1/1, then Healthy again:
```
t	app_health	hpa_scalingactive	deploy_ready
1796410892.561	Healthy	True/ValidMetricFound	1/1
1796410894.732	Healthy	True/ValidMetricFound	1/1
1796410896.922	Progressing	True/ValidMetricFound	1/2
1796410899.102	Healthy	True/ValidMetricFound	1/1
1796410901.277	Degraded	False/FailedGetResourceMetric	1/1
1796410903.452	Degraded	False/FailedGetResourceMetric	1/1
1796410905.629	Degraded	False/FailedGetResourceMetric	1/1
1796410907.802	Degraded	False/FailedGetResourceMetric	1/1
1796410909.975	Degraded	False/FailedGetResourceMetric	1/1
1796410912.160	Degraded	False/FailedGetResourceMetric	1/1
1796410914.340	Degraded	False/FailedGetResourceMetric	1/1
1796410916.521	Degraded	False/FailedGetResourceMetric	1/1
1796410918.696	Degraded	False/FailedGetResourceMetric	1/1
1796410920.865	Degraded	False/FailedGetResourceMetric	1/1
1796410923.039	Degraded	False/FailedGetResourceMetric	1/1
1796410925.213	Degraded	False/FailedGetResourceMetric	1/1
1796410927.392	Degraded	False/FailedGetResourceMetric	1/1
1796410929.573	Degraded	False/FailedGetResourceMetric	1/1
1796410931.749	Healthy	True/ValidMetricFound	1/1
1796410933.923	Healthy	True/ValidMetricFound	1/1
1796410936.098	Healthy	True/ValidMetricFound	1/1
```

## Why: Argo CD's HPA health check (gitops-engine/pkg/health/health_hpa.go)
v3.4.16 `checkConditions` (one loop: the first healthy condition returns Healthy):
```go
func checkConditions(conditions []hpaCondition, progressingStatus *HealthStatus) (*HealthStatus, error) {
	for _, condition := range conditions {
		if isDegraded(&condition) {
			return &HealthStatus{Status: HealthStatusDegraded, Message: condition.Message}, nil
		}
		if isHealthy(&condition) {
			return &HealthStatus{Status: HealthStatusHealthy, Message: condition.Message}, nil
		}
	}
	return progressingStatus, nil
}
```
v3.5.10 `checkConditions` (two loops: any degraded condition wins first):
```go
func checkConditions(conditions []hpaCondition, progressingStatus *HealthStatus) (*HealthStatus, error) {
	for _, condition := range conditions {
		if isDegraded(&condition) {
			return &HealthStatus{Status: HealthStatusDegraded, Message: condition.Message}, nil
		}
	}
	for _, condition := range conditions {
		if isHealthy(&condition) {
			return &HealthStatus{Status: HealthStatusHealthy, Message: condition.Message}, nil
		}
	}
	return progressingStatus, nil
}
```
(Struct literals condensed to one line here; the article's image shows the files verbatim.) `isHealthy` is
AbleToScale or ScalingLimited with status True; `isDegraded` includes ScalingActive/FailedGetResourceMetric in both
versions. v3.5.0 and v3.6.4 have the same two loops. Sources:
https://github.com/argoproj/argo-cd/blob/v3.4.16/gitops-engine/pkg/health/health_hpa.go ,
https://github.com/argoproj/argo-cd/blob/v3.5.10/gitops-engine/pkg/health/health_hpa.go ,
https://github.com/argoproj/argo-cd/blob/v3.5.0/gitops-engine/pkg/health/health_hpa.go ,
https://github.com/argoproj/argo-cd/blob/v3.6.4/gitops-engine/pkg/health/health_hpa.go

## Upstream (checked 6 Dec 2026)
- PR https://github.com/argoproj/argo-cd/pull/31114 "fix(health): grace window for transient HPA metric failures (#31044)",
  merged 2 Dec 2026: an HPA with a FailedGet...Metric reason reports Progressing for 2 minutes from the condition's
  lastTransitionTime, then Degraded. Cherry-picked to release-3.6 (PR 31434, merged 2 Dec) and release-3.5 (PR 31435, merged 2 Dec).
- Tag commit dates: v3.4.16 2026-12-01T20:31Z, v3.5.10 2026-12-01T20:35Z, v3.6.4 2026-12-01T22:34Z, v3.5.0 2026-08-04.
  Newest tags on 6 Dec: v3.4.16, v3.5.10, v3.6.4 (`git ls-remote --tags https://github.com/argoproj/argo-cd`).

## Recheck on the fixed releases (17 Dec 2026)
Run 50047254820 (commit 36845ca, branch recheck-argocd-hpa-fix, started by hand, two runners), evidence in
`evidence/fixed-releases-2026-12-17/run1` and `run2`. `run.sh` had `CONFIGS="v3.5.10:app v3.5.12:app v3.5.13:app v3.6.7:app"`
as its default on that branch and `check.sh` called `fix-in-tags.sh` first; nothing else differed. Files copied from the job logs.

| config | app Degraded during a rollout | window with HPA ScalingActive=False, first to last sample (s) | app health in that window | first sync |
| --- | --- | --- | --- | --- |
| v3.5.10 app | 3 of 3, 3 of 3 | run1 12.9, 12.9, 12.9; run2 27.7, 27.7, 12.8 | Degraded | Progressing to Degraded, 2 of 2 |
| v3.5.12 app | 0 of 3, 0 of 3 | run1 27.9, 27.9, 12.9; run2 27.7, 27.7, 27.8 | Progressing | Synced Healthy, 2 of 2 |
| v3.5.13 app | 0 of 3, 0 of 3 | run1 43.1, 12.9, 27.9; run2 42.6, 27.7, 12.8 | Progressing | Synced Healthy, 2 of 2 |
| v3.6.7 app | 0 of 3, 0 of 3 | rollouts 2-3: run1 27.9, 12.9; run2 27.7, 12.8 | Progressing | timed out (300s), 2 of 2, so rollout 1 was the install |

`fix-in-tags.tsv` (same in both runs): the grace window is in `health_hpa.go` at v3.5.11, v3.5.12, v3.5.13, v3.6.5, v3.6.6 and
v3.6.7, not at v3.4.16, v3.5.10 or v3.6.4. PR 31730 (merged 15 Dec) names v3.5.12 and v3.6.6 as the first published releases.

## Run it
```bash
bash check.sh                      # all four configs, ~40 min on a GitHub runner
CONFIGS="v3.5.10:app" bash check.sh  # one version
```
Needs Docker, kind, kubectl, jq, curl and python3. No cloud account.
