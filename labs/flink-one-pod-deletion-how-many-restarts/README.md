# A Flink TaskManager dies: when does the job notice, and how many restarts does it count?

Read the write-up: [Count Flink Restarts in Splunk With OpenTelemetry](https://showmerit.com/abhimanyu/articles/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/)

Run: `bash check.sh`. It needs Docker, kind and kubectl, takes about 33 minutes, and costs nothing. It makes a one-node kind
cluster and deletes it again. Same Flink settings and job as `../count-flink-restarts-in-splunk-with-opentelemetry-3-pod`,
no Splunk. The OpenTelemetry Collector (contrib 0.167.0) with the Flink receiver runs in every arm and prints what it reads.

Seven arms, three losses each:

| Arm | Flink | How the TaskManager goes away | Changed setting |
| --- | --- | --- | --- |
| f1-delete | 1.20.6 | `kubectl delete pod` | |
| f1-killpod | 1.20.6 | `kill -9` on the process, then the pod is deleted | |
| f1-oom | 1.20.6 | `kill -9`, the container restarts in the same pod | |
| f1-killpod-heartbeat-2s | 1.20.6 | like f1-killpod | `heartbeat.interval: 2000` on the JobManager |
| f1-killpod-delay-20s | 1.20.6 | like f1-killpod | restart delay 20 s instead of 5 s |
| f2-delete, f2-killpod | 2.3.1 | like the first two | |

Evidence: [run 50167523407](https://github.com/Abhimanyu9988/showmerit/actions/runs/50167523407), two separate runners.
`evidence/run1` and `evidence/run2` hold `summary.tsv` (one line per loss), and per arm a timeline from the JobManager log,
the REST API's changes, the receiver's readings and the settings.

Two earlier runs, [50154359193](https://github.com/Abhimanyu9988/showmerit/actions/runs/50154359193) and
[50161019848](https://github.com/Abhimanyu9988/showmerit/actions/runs/50161019848), are not used: the script deleted one pod
too early on one of the two machines, because Flink's REST answers can be about 3 s old. Two dead TaskManagers then counted
as one restart. The last run waits properly.
