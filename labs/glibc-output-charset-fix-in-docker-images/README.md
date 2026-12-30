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
