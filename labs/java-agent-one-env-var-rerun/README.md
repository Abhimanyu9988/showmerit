# Rerun: one environment variable, agents 2.33.1 and 2.34.0, on Docker only

Reruns the article [OpenTelemetry Java Agent in Splunk APM: One Env Var](https://showmerit.com/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/) without AWS or Splunk. It uses the same app, images and load script, and reads what the agent sends at a plain OpenTelemetry Collector.

```bash
bash check.sh   # Docker, about 20 minutes, writes evidence/local
```
