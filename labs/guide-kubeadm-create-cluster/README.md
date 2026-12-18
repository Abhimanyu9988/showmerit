# Kubernetes 1.38: "Creating a cluster with kubeadm", followed word for word

Guide: https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/ and then https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/ (source read 18 Dec 2026, `guide-as-read/`, text CC BY 4.0 by The Kubernetes Authors; the containerd page is Apache 2.0).

`check.sh` runs every command in order on the GitHub runner itself, after removing Docker from it. Throwaway machines only. Lines marked `[ours]` are not in the guide. Evidence goes to `$OUT`.
