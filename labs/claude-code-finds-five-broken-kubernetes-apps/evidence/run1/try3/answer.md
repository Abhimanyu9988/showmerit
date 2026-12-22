Five apps are broken, each for a different reason.

| App | Symptom | Root cause | Fix |
|---|---|---|---|
| **api** | CrashLoopBackOff, log says `FATAL: DATABASE_URL is not set` | The key in ConfigMap `api-config` is misspelled `DATABSE_URL` | Rename the key, then restart the deployment |
| **cart** | Running but never Ready | The readiness probe checks port 8081, but the app listens on 8080 | Point the probe at 8080 |
| **checkout** | Pod is healthy, but the Service has no endpoints | The Service selector is `app=chekout`, but the pod label is `app=checkout` | Correct the selector |
| **web** | ImagePullBackOff | The image tag `python:3.13-alpin` doesn't exist | Use `python:3.13-alpine` |
| **worker** | CrashLoopBackOff, `OOMKilled` | The 48Mi memory limit is too low, as the code allocates about 60 MiB on top of the Python runtime | Raise the limit to 128Mi, the same as the other apps |

- **After the fix:** check that `worker` stays up with no new restarts. It has no readiness probe, and 128Mi is based on reading the code, not on measured usage.
- **Database:** `DATABASE_URL` points to `db.shop`, but I saw no `db` Service in `shop`. The current code only checks that the variable is set, so this won't stop `api` from starting. If a real database is expected there, it's missing.
- **Source manifests:** make the same changes in your YAML files, or the next `kubectl apply` could bring these faults back.

I haven't run any of these commands.

```bash
kubectl patch configmap api-config -n shop --type merge -p '{"data":{"DATABASE_URL":"postgres://db.shop:5432/shop","DATABSE_URL":null}}'
kubectl rollout restart deployment/api -n shop
kubectl patch deployment cart -n shop --type json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/port","value":8080}]'
kubectl patch service checkout -n shop --type merge -p '{"spec":{"selector":{"app":"checkout"}}}'
kubectl set image deployment/web web=python:3.13-alpine -n shop
kubectl set resources deployment/worker -n shop -c worker --limits=memory=128Mi
```