# Claude Fable 5.2 vs Opus 5.5 vs Sonnet 5.5 vs Haiku 5.5 on 8 DevOps tasks

Read the write-up: [Claude Fable 5.2 vs Opus 5.5, Sonnet 5.5 and Haiku 5.5: 8 DevOps Tasks, All Correct, a 66x Price Gap](https://showmerit.com/abhimanyu/articles/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/)

Asks the four current Claude models the same 8 everyday DevOps tasks, once each per run, and checks every answer with
code, not with a model:

| Task | What the model gets | How the answer is checked |
| --- | --- | --- |
| `cidr` | 6 candidate CIDR blocks and an existing /18 | overlap list and AWS usable-address count compared with Python's `ipaddress` |
| `jq` | `kubectl get pods -o json` output | the jq filter is run with `jq -r`; its lines must equal the expected pod list |
| `regex` | the DNS-1123 label rule | the pattern is run with `re.fullmatch` on 7 valid and 9 invalid names |
| `cron` | "every 15 min, 09:00-17:45, Mon-Fri" | the 5 fields are expanded minute by minute over February 2027 and compared |
| `python_fix` | a buggy duration parser | the returned module runs 14 assertions in a subprocess with an empty environment |
| `logs` | 400 Kubernetes event lines | pod, count and first timestamp of the most OOMKilled pod compared exactly |
| `requests` | a Deployment with an init container | total CPU and memory requests, using the effective pod request rule |
| `yaml_fix` | a Deployment kubectl rejects | the returned YAML is parsed and 7 properties are checked |

Each call is priced from the usage the API returned, at list prices (read 9 Dec 2026 from
https://platform.claude.com/docs/en/about-claude/pricing). Every model runs with its default effort and
`max_tokens` 16000; nothing else is set.

## Run it

```bash
CLAUDE_LAB_API_KEY=sk-ant-... bash check.sh   # a key with a spend limit; about $0.45 a run (measured: $0.445 and $0.462)
MOCK=1 bash check.sh                          # no key, no calls: proves the checkers with canned answers
```

Needs python3 and jq. Results land in `evidence/local/`: `run.log`, `models.json` (the model list the API returned),
`prompts.json` (the exact prompts), `results.tsv` (one row per call), `summary.txt` and `answers/` (each model's text
answer). The key is read from the environment and never written anywhere.

## Files

- `check.sh`: installs PyYAML if missing and runs `run.py`.
- `run.py`: the tasks, the checks, the API calls and the summary.
- `evidence/run1`, `evidence/run2`: two runs on two separate GitHub runners, rebuilt from the job log (check.sh prints the
  evidence folder there on GitHub Actions). A first pair of runs (GitHub Actions run 48423240426) also scored 8 of 8 for every
  model; its files couldn't be downloaded, which is why check.sh now prints them, so the evidence here is from the second pair.
