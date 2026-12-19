# The Anthropic and OpenAI Go SDKs got smaller. Does your upgrade get you that?

Both teams made their Go SDK smaller between 15 and 18 December 2026, after [a blog post about it](https://jo3-l.dev/posts/chonky-sdk/). The changes are in
[anthropic-sdk-go](https://github.com/anthropics/anthropic-sdk-go) 2.23.0 and [openai-go](https://github.com/openai/openai-go) 4.9.0, 4.10.0 and 4.13.0 (their changelogs).
This lab builds one small program with each version. It only builds: nothing is started, no API key, no cloud account.

```bash
bash check.sh   # needs Docker, about 10 minutes
```

## Result, 19 December 2026, 2 runs on 2 runners, every byte count the same

GitHub Actions run [50457028742](https://github.com/Abhimanyu9988/showmerit/actions/runs/50457028742). Go 1.27.5, linux/amd64, `CGO_ENABLED=0`, MB = million bytes.

| In the program | Version | Size | Size with `html/template` also used | The same, stripped (`-s -w`) |
| --- | --- | --- | --- | --- |
| no SDK | | 8.7 | 12.7 | 8.7 |
| Anthropic, old path | 1.84.0, its newest | 17.4 | 24.5 | 16.6 |
| Anthropic `/v2` | 2.22.0, before | 18.5 | 27.5 | 18.5 |
| Anthropic `/v2` | 2.23.0, smaller | 13.4 | 19.4 | 13.3 |
| Anthropic `/v2` | 2.25.0, newest | 13.6 | 19.7 | 13.5 |
| OpenAI `/v3` | 3.111.0, its newest | 35.1 | 42.3 | 29.4 |
| OpenAI `/v4` | 4.8.0, before | 38.6 | 45.2 | 31.5 |
| OpenAI `/v4` | 4.10.0, smaller | 28.5 | 35.0 | 23.8 |
| OpenAI `/v4` | 4.14.0, newest | 28.7 | 36.1 | 24.5 |

Go 1.26.12 gives nearly the same picture; those rows, the versions in between and the gzip sizes are in `evidence/*/results.tsv`.

**A normal upgrade stays on the old path.** From Anthropic 1.80.0, `go get ...@upgrade`, `go get ...@latest` and `go get -u ./...` all stop at 1.84.0.
From OpenAI 3.107.0 they stop at 3.111.0. Nothing they printed mentions the new path. That is how Go handles major versions, not a mistake of either team:
`/v2` and `/v4` are separate modules, and you get them by changing the import path.

**Changing only the import path** was enough for four of five small programs: a plain call and a stream with a tool (Anthropic), a plain call and a chat stream (OpenAI).
The fifth, OpenAI embeddings, stopped compiling, because `Embedding` is no longer a plain `[]float64`. OpenAI's
[migration guide](https://github.com/openai/openai-go/blob/v4.0.0/docs/MIGRATION_4.0.0.md) says to read `.OfFloatArray`; that line wasn't tested here.

## Limits

- Small programs. A real one that already links a lot can save more or less. The blog post's 75 MB was not reproduced.
- Compiling isn't running. OpenAI's guide lists requests that compile unchanged and send different JSON, so read it before you move.
- In one case, `go get -u all` in the Anthropic 1.80.0 project ended with exit 1 and changed nothing. The reason wasn't looked into.
- linux/amd64 only. Memory needed to compile wasn't measured.

`evidence/` was copied from the job logs; each `results.tsv` has the SHA-256 the lab printed.
