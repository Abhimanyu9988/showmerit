---
title: 'When Does kubectl apply Restart Kubernetes Pods? Explained Simply'
question: When does kubectl apply restart Kubernetes pods?
answer: kubectl apply replaces your pods only when it changes the pod part of the Deployment (the pod template), for example a new container image. Other changes, like an annotation on the Deployment or a new ConfigMap value, leave the running pods alone.
description: 'When does kubectl apply restart your Kubernetes pods? Only when the pod template changes. In our test, 5 of 9 steps replaced all 3 pods, exactly the ones that changed the pod template. What a pod and a Deployment are, and how kubectl diff shows a change first.'
date: '2026-12-13'
video: cOX0hNDJz7k
video_title: When Does kubectl apply Restart Kubernetes Pods? Explained Simply
video_date: '2026-12-11'
sources:
- title: Kubernetes documentation, "Deployments"
  url: https://kubernetes.io/docs/concepts/workloads/controllers/deployment/
- title: Kubernetes documentation, "Pods"
  url: https://kubernetes.io/docs/concepts/workloads/pods/
- title: Kubernetes documentation, "kubectl diff"
  url: https://kubernetes.io/docs/reference/kubectl/generated/kubectl_diff/
related:
- kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods
- eks-canary-releases-alb
---

## What is a pod?

A pod is one running copy of your app in Kubernetes. Our test app ran three of them.

## What is a Deployment?

A Deployment is the recipe for those pods: which image to run, and how many copies. kubectl apply sends your recipe file to the cluster.

## Which changes replace the pods?

Only changes to the pod part of the recipe, the pod template. In our test, a new image replaced all three pods. A note (annotation) on the Deployment itself, or a new value in a ConfigMap, replaced none, and the running pods kept the old ConfigMap value.

## How can I check before I apply?

Run kubectl diff first. It shows exactly what will change in the cluster before you apply it.

## What surprised us?

Re-applying an unchanged Git file still replaced all three pods. Another tool had patched the Deployment in place, so applying the file changed the pod template back and undid one setting that tool had added. kubectl diff showed that line first. Every step is in the full lab: [kubectl apply vs kubectl rollout restart, 9 steps on one Kubernetes Deployment](/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/).
