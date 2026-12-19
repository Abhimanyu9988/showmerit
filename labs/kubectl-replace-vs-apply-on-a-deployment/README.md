# kubectl replace next to kubectl apply, on one Deployment

Runs the same change with `kubectl apply -f` and with `kubectl replace -f` and counts which pods survive, on Kubernetes 1.34.0 and 1.38.0. Every case gets its own namespace and a fresh Deployment with 3 pods. Belongs to the article [kubectl apply vs kubectl rollout restart](https://showmerit.com/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/).

```bash
bash check.sh   # Docker, curl and jq; two throwaway kind clusters, writes evidence/local
```
