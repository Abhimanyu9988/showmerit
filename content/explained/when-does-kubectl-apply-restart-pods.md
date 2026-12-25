---
title: 'When Does kubectl apply Restart Kubernetes Pods? Explained Simply'
question: When does kubectl apply restart Kubernetes pods?
answer: kubectl apply replaces your pods only when it changes the pod part of the Deployment (the pod template), for example a new container image. Other changes, like an annotation on the Deployment or a new ConfigMap value, leave the running pods alone.
description: 'To update a pod in Kubernetes, change the pod template and run kubectl apply. In our test that replaced 3 of 3 pods; changes outside it replaced 0.'
date: '2026-12-13'
updated: '2026-12-25'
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

## How do I update a pod in Kubernetes?

Change the pod part of your Deployment file, for example the image, then run kubectl apply. Kubernetes doesn't edit the running pods. It makes new ones from the new recipe and removes the old ones. In our test, a new image replaced all three.

## How do I restart or redeploy pods without changing the file?

Run `kubectl rollout restart deployment/<name>`, which writes a restart time into the pod template, and Kubernetes then swaps the old pods for new ones (all three of them when we ran it on our test app). They're built from the spec that's already in the cluster, so if you've edited your file and haven't applied it yet, that edit won't be in there and you need kubectl apply. The restart is step 6 of the [full lab](/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/).

## Which changes replace the pods?

Only changes to the pod part of the recipe, the pod template. In our test, a new image replaced all three pods. A note (annotation) on the Deployment itself, or a new value in a ConfigMap, replaced none, and the running pods kept the old ConfigMap value.

## How can I check before I apply?

Run kubectl diff first. It shows exactly what will change in the cluster before you apply it.

## What surprised us?

Re-applying an unchanged Git file still replaced all three pods. Another tool had patched the Deployment in place, so applying the file changed the pod template back and undid one setting that tool had added. kubectl diff showed that line first. Every step is in the full lab: [kubectl apply vs kubectl rollout restart, 9 steps on one Kubernetes Deployment](/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/).
