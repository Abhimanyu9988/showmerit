---
title: 'What Is Autoscaling? Kubernetes Autoscaling Explained Simply'
question: What is autoscaling?
answer: Autoscaling means an app adds copies of itself when lots of people show up and removes them when it gets quiet, so it only uses what it needs.
description: 'What is autoscaling? How an app adds copies of itself on busy days and removes them when it is quiet, shown with a real Kubernetes HorizontalPodAutoscaler from our lab: at least 1 copy, at most 3, add one above 80% CPU.'
date: '2026-12-13'
video: fuxcOpLgE70
video_title: What Is Autoscaling? Kubernetes Autoscaling Explained in Simple Words
video_date: '2026-12-06'
sources:
- title: Kubernetes documentation, "Horizontal Pod Autoscaling"
  url: https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/
related:
- argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded
- eks-app-slow-cpu-fine-scale-on-splunk-latency-with-keda
---

## Why do apps need autoscaling?

Think of a shopping site during a big sale. Many more people show up than on a normal day. With autoscaling, the app adds more copies of itself while it's busy and removes them when it gets quiet again.

## How does autoscaling work in Kubernetes?

In Kubernetes, a HorizontalPodAutoscaler sets the rules. In our Argo CD lab it said: keep at least 1 copy, never more than 3, and add a copy when the copies get busier than 80% CPU. "Horizontal" means it adds more copies (pods) rather than making one copy bigger.

## What does the autoscaler need to decide?

It needs readings from the app's copies, such as how busy their CPU is. Right after an update, [a new copy replaces the old one](/explained/when-does-kubectl-apply-restart-pods/), and for a short while there may be no reading yet. In our lab that was normal and nothing was broken.

## What did our lab find?

On Argo CD 3.5.10 the app showed "Degraded" in 3 of 3 rollouts, for 13 to 43 seconds, while the Deployment reported 1/1 ready. Argo CD 3.4.16 showed it in 0 of 3. Both lab runs gave the same counts. The fix is in Argo CD 3.5.12 and 3.6.6: in our rerun on 17 Dec 2026, 3.5.12, 3.5.13 and 3.6.7 never went Degraded during a rollout. Full lab: [43 seconds of "Degraded" on a healthy Kubernetes rollout](/abhimanyu/articles/argocd-app-wait-fails-on-healthy-rollouts-hpa-degraded/).
