<!-- code blocks of https://docs.ray.io/en/latest/kuberay/getting-started/operator-installation.html, in page order, cut from the live page's HTML (read 2 Jan 2027) -->

```sh
kind create cluster --image=kindest/node:v1.26.0
```

```sh
helm repo add kuberay https://ray-project.github.io/kuberay-helm/
helm repo update
kubectl create namespace ray-system
helm install kuberay-operator kuberay/kuberay-operator --version 1.7.0 -n ray-system
```

```sh
# Install CRD and KubeRay operator into the ray-system namespace.
kubectl create namespace ray-system
kubectl create -k "github.com/kuberay-project/kuberay/ray-operator/config/default?ref=v1.7.0" -n ray-system
```

```sh
kubectl get pods -n ray-system
```

```text
NAME                                READY   STATUS    RESTARTS   AGE
kuberay-operator-6bc45dd644-gwtqv   1/1     Running   0          24s
```
