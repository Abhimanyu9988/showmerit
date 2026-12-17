# Rerun: one environment variable, agents 2.33.1 and 2.34.0, on Docker only

Reruns the article [OpenTelemetry Java Agent in Splunk APM: One Env Var](https://showmerit.com/abhimanyu/articles/opentelemetry-java-agent-in-splunk-apm-one-env-var-zero-code/) without AWS or Splunk. It uses the same app, images and load script, and reads what the agent sends at a plain OpenTelemetry Collector.

```bash
bash check.sh   # Docker, about 18 minutes, writes evidence/local
```

## Result, 17 December 2026

[Run 50107316846](https://github.com/Abhimanyu9988/showmerit/actions/runs/50107316846), two separate runners, files in `evidence/run1` and `evidence/run2`:

- The same 25 metric names in all 8 tests with the agent, the two HTTP duration metrics included. Nothing arrived without the agent.
- 4 spans in 14,202 of 14,210 requests. The other 8, one per test, had two extra Postgres spans.
- Startup took about 2.5 times as long with the agent, at every CPU limit tried.
- Times and memory differ between the two machines, so read them as ranges.
