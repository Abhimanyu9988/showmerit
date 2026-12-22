# Claude Code, read-only, on five broken Kubernetes apps

We broke five small apps in a throwaway cluster, each in its own way, and asked Claude Code what was wrong. It could look but not change anything: its account has Kubernetes' built-in `view` role, and it may only run `kubectl get`, `describe` and `logs`. It ends its answer with the commands to run. The script runs them with an admin account and checks if every app really answers.

## What came back (22 December 2026, two machines, three tries each)

| Try | Time to the answer | Apps working after its commands | Cost |
|---|---|---|---|
| Machine 1, 1 | 17.7 s | 5 of 5 | $0.090 |
| Machine 1, 2 | 19.4 s | 5 of 5 | $0.082 |
| Machine 1, 3 | 17.7 s | 5 of 5 | $0.076 |
| Machine 2, 1 | 17.1 s | 5 of 5 | $0.089 |
| Machine 2, 2 | 18.3 s | 5 of 5 | $0.079 |
| Machine 2, 3 | 16.1 s | 5 of 5 | $0.075 |

| App | What was wrong | What `kubectl get pods` shows |
|---|---|---|
| api | a typo in a ConfigMap key, so `DATABASE_URL` is empty | CrashLoopBackOff |
| web | a typo in the image tag | ImagePullBackOff |
| worker | a memory limit under what it needs (OOMKilled) | CrashLoopBackOff |
| cart | the readiness probe checks the wrong port | Running, 0/1 |
| checkout | a typo in the Service selector | **Running, 1/1: looks healthy** |

- Claude Code 2.1.355, model Claude Sonnet 5.6, kind 0.30.0, Kubernetes 1.34.0. Six commands in every answer.
- Checked before each run: the account can't delete pods, can't patch Deployments and can't read Secrets.
- After the commands it took 13 to 16 seconds until all five apps worked.
- These are small apps with one clear fault each, and their code was readable in the cluster. A real incident can be messier. Read the commands before you run them.
- Claude reads what you let it read. Logs and ConfigMaps go to the model, so check that they hold nothing private.
- Two earlier runs didn't count: a setup command failed in the first, and in the second a sandbox setting stopped Claude Code before its first command on one machine, while our own healthy app used too much memory on the other.

Run: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/51074748647 . Every answer, the commands it looked with and the state before and after are in `evidence/`.

## Try it on your own cluster

`readonly.yaml` only makes the account. Until kubectl logs in as that account, Claude looks with your own login, and with an admin login it could read Secrets too. So make a separate kubeconfig first (the same steps as in `check.sh`):

```bash
kubectl apply -f readonly.yaml
TOKEN=$(kubectl create token claude-readonly -n default --duration=1h)
SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
kubectl config view --raw --minify --flatten -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > ca.crt

export KUBECONFIG=$PWD/readonly.conf
kubectl config set-cluster lab --server="$SERVER" --certificate-authority=ca.crt --embed-certs=true
kubectl config set-credentials claude --token="$TOKEN"
kubectl config set-context lab --cluster=lab --user=claude
kubectl config use-context lab
kubectl auth can-i get secrets -A
```

The last line has to say `no`. Then, in the same terminal (`prompt.txt` is the question, change the namespace in it to yours):

```bash
claude -p "$(cat prompt.txt)" --tools Bash --allowedTools "Bash(kubectl get:*)" "Bash(kubectl describe:*)" "Bash(kubectl logs:*)"
```

Run the commands it gives you from another terminal, with your own login, after you have read them.
