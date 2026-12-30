# Do official Docker images already have the glibc OUTPUT_CHARSET fix?

On 8 Dec 2026 the GNU C Library published advisory GLIBC-SA-2026-0033 (CVE-2026-136270): glibc 2.2 to 2.44 did not
remove the `OUTPUT_CHARSET` environment variable before starting setuid programs. glibc 2.45 fixes it, and Ubuntu
(USN-9730-1) and Debian (DSA-6693-1) shipped fixed `libc6` packages the same day.

This lab pulls the official Ubuntu, Debian, Python and Node images and reads, for each one:

- the `libc6` version as pulled,
- the version `apt` offers after `apt-get update`,
- the version after `apt-get install --only-upgrade libc6`,

and compares each with the fixed version the maker lists. It also reads the free GitHub runner's own `libc6`.
It reads package versions only: there is no exploit code here.

Run it yourself (needs Docker):

```
bash labs/glibc-output-charset-fix-in-docker-images/check.sh
```

Results go to `evidence/local/results.tsv`.

Sources: [glibc advisories, oss-security, 8 Dec 2026](https://www.openwall.com/lists/oss-security/2026/12/08/8),
[USN-9730-1](https://ubuntu.com/security/notices/USN-9730-1),
[Debian tracker](https://security-tracker.debian.org/tracker/CVE-2026-136270).

## Result, 30 Dec 2026 (two runners, same answer)

Run [52682108825](https://github.com/Abhimanyu9988/showmerit/actions/runs/52682108825): attempt 1 and attempt 2 wrote
byte-for-byte the same `results.tsv` and `images.txt` (same image digests). Evidence: `evidence/run1/`, `evidence/run2/`.

| Image, pulled 30 Dec 2026 | libc6 as pulled | Fixed version (maker) | Has the fix as pulled | After `--only-upgrade libc6` |
|---|---|---|---|---|
| ubuntu:22.04 | 2.35-0ubuntu3.19 | 2.35-0ubuntu3.19 | yes | 2.35-0ubuntu3.20 |
| ubuntu:24.04 | 2.39-0ubuntu8.13 | 2.39-0ubuntu8.13 | yes | 2.39-0ubuntu8.14 |
| **ubuntu:26.04** | **2.43-2ubuntu2.7** | 2.43-2ubuntu2.8 | **no** | 2.43-2ubuntu2.9 (yes) |
| **ubuntu:26.10** | **2.44-1ubuntu2.1** | 2.44-1ubuntu2.2 | **no** | 2.44-1ubuntu2.3 (yes) |
| debian:12, debian:12-slim | 2.36-9+deb12u15 | 2.36-9+deb12u15 | yes | unchanged |
| debian:13, debian:13-slim | 2.41-12+deb13u6 | 2.41-12+deb13u6 | yes | unchanged |
| python:3.13-slim, python:3.14-slim (trixie) | 2.41-12+deb13u6 | 2.41-12+deb13u6 | yes | unchanged |
| node:22-slim, node:24-slim (bookworm) | 2.36-9+deb12u15 | 2.36-9+deb12u15 | yes | unchanged |
| GitHub runner (Ubuntu 26.04 host) | 2.43-2ubuntu2.8 | 2.43-2ubuntu2.8 | yes | not changed |

What to do: in a Dockerfile `FROM ubuntu:26.04` or `FROM ubuntu:26.10`, run `apt-get update && apt-get upgrade -y`
(or at least `apt-get install --only-upgrade libc6`) until those tags are rebuilt.

What this lab didn't test: whether the bug can be used inside a container (no exploit code was run); other tags,
architectures than amd64, Alpine (musl, not glibc), Red Hat family images, and images built on top of these.
