I found five broken apps in `shop`, each with its own cause. I changed nothing.

| App | Symptom | Root cause | Fix |
|---|---|---|---|
| **api** | CrashLoopBackOff, logs `FATAL: DATABASE_URL is not set` | The key in ConfigMap `api-config` is misspelled `DATABSE_URL` | Rename the key, then restart |
| **web** | ImagePullBackOff | Image tag is misspelled `python:3.13-alpin` | Use `python:3.13-alpine` |
| **cart** | Running but never Ready | Readiness probe checks port 8081, but the app listens on 8080 | Point the probe at 8080 |
| **checkout** | Pod is Ready, but the Service has no endpoints | Service selector is misspelled `app=chekout` | Change it to `app=checkout` |
| **worker** | CrashLoopBackOff, `OOMKilled` (exit 137) | The 48Mi memory limit is too low, since the code allocates about 60 MiB on top of the Python runtime | Raise the limit to 128Mi |

**Check the database too:** `DATABASE_URL` points to `db.shop:5432`, but I saw no `db` Service in `shop`. The current code only checks that the variable is set, so `api` should start anyway. If it is meant to connect to a database, that still needs looking into.

After running the commands, check the result with `kubectl get pods,endpoints -n shop`. Make the same fixes in your source manifests, or the next apply could bring these problems back.

```bash
kubectl patch configmap api-config -n shop --type merge -p '{"data":{"DATABASE_URL":"postgres://db.shop:5432/shop","DATABSE_URL":null}}'
kubectl rollout restart deployment/api -n shop
kubectl set image deployment/web web=python:3.13-alpine -n shop
kubectl patch deployment cart -n shop -p '{"spec":{"template":{"spec":{"containers":[{"name":"cart","readinessProbe":{"httpGet":{"port":8080}}}]}}}}'
kubectl patch service checkout -n shop -p '{"spec":{"selector":{"app":"checkout"}}}'
kubectl set resources deployment/worker -n shop -c worker --limits=memory=128Mi
```