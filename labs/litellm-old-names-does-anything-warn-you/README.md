# On an old LiteLLM image name, does anything warn you?

LiteLLM fixed five proxy advisories on 18 December 2026. The `latest` and `main-stable` tags of `litellm-database` and `litellm-non_root` stopped at 1.110.4 in November, which is in the affected range (only the 1.108 LTS line still comes out under these names) ([the other lab](../litellm-old-image-names-stay-on-1-110-4)). This one asks whether you'd notice.

Run on 19 December 2026, 15:03 to 15:08 UTC, on two machines, every result table the same: https://github.com/Abhimanyu9988/showmerit/actions/runs/50502396045

**Renovate 45.43.8, recommended settings, on a small repository:**

| In your file | Renovate offers |
|---|---|
| `litellm-database:v1.110.3` | 1.110.4 |
| `litellm-database:v1.110.4` | nothing, no warning |
| `litellm-non_root:v1.110.4` | nothing, no warning |
| chart `litellm-helm` 1.110.4 | nothing, no warning |
| `litellm:v1.110.4` | 1.114.2 |

**The tags:** under the two old names there is no 1.112.9, 1.113.7, 1.114.1 or 1.114.2 (`manifest unknown`). There is a 1.108.33, which is a fixed version. Under `litellm` all of them are there.

**The release notes** of 1.114.1 and 1.114.2 still say, under "Verify this release": "Same command for `litellm-database`, `litellm-non_root` and the `docker.io/litellm/*` images". For the first two there is nothing to verify. LiteLLM did announce the change, in the [notes of 1.111.0](https://docs.litellm.ai/release_notes/v1.111.0/v1-111-0).

**Don't use the scanner files as a result.** `osv.txt` and `grype.tsv` show no match for the five advisories, but the script has no control that proves the question was asked well, and the lists may simply not have had a day-old advisory yet.

Not tested: Dependabot, Renovate with other settings, the Docker Hub names in Renovate, and whether any of the bugs works.

Run it: `bash check.sh` (Docker, Node.js with npx, Python 3, a GitHub token in `GH_TOKEN` for the release notes).
