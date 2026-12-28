# OpenSSH 10.6 to 10.7: what changes for an everyday user

28 December 2026, two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/52341719325

OpenSSH 10.7 came out on 28 December 2026 ([release notes](https://www.openssh.org/releasenotes.html), [10.6 notes](https://www.openssh.org/txt/release-10.6)). Its notes list more than 30 "potentially-incompatible changes". We built 10.6p2 and 10.7p1 from the signed tarballs on cdn.openbsd.org (checksums and signing key pinned in `check.sh`), in the same Debian 13 container, and did the same everyday steps with each. Client and server only talk to each other on 127.0.0.1.

| Step | 10.6p2 | 10.7p1 |
|---|---|---|
| `ssh-keygen` with no `-t` | `id_ed25519`, ED25519 | **`id_ecdsa`, ECDSA 384** |
| Host keys from `ssh-keygen -A` | ecdsa, ed25519, mldsa44_ed25519, rsa | the same plus **mldsa87_p384** |
| Login with an existing ed25519 key | works | works |
| Key exchange chosen | mlkem768x25519-sha256 | mlkem768x25519-sha256 |
| Host key type chosen (same version both sides) | ssh-ed25519 | **ssh-mldsa44-ed25519** |
| Old client to new server, new client to old server | works | works |
| `ssh -C` | works, zlib | works, zlib |
| sftp upload and download, 1 MiB | same file back | same file back |
| sftp `get /proc/self/status` | read | **refused: Permission denied** |
| `scp -r` of a folder with `.hidden` | both files | both files |
| `scp -O 'host:d/*'` | a.txt | a.txt |
| `ssh -G 'web*'` | exit 0 | **refused: "hostname contains invalid characters"** |
| `ssh -G -o KexAlgorithms=-*` | exit 0 | **refused: "invalid argument"** |
| `ControlPath /tmp/cm-%C`, same host and user | one name | **another name** |
| `ssh -O check` on a master opened by 10.6 | Master running | **No such file or directory** |
| `ssh-keyscan -O json` | Unsupported -O option | JSON |
| The new default key, login to the other version's server | works | works |

Every change in bold is one the 10.7 notes announce.

## What it means when you upgrade
- **New keys are ECDSA P-384 unless you say `-t`.** The file is `~/.ssh/id_ecdsa`, not `id_ed25519`. Your old ed25519 key keeps working. A 10.6 server accepted the new default key. If a script or a guide expects `id_ed25519`, pass `-t ed25519`.
- **Connection sharing starts over once.** `%C` gives a different name on 10.7, so a master opened before the upgrade isn't found. It isn't broken: the next connection opens a new master.
- **`ssh 'web*'` and `-o KexAlgorithms=-*` now stop with an error.** They are still allowed in config files.
- **sftp-server on Linux won't open `/proc`.** The server can allow it again with `-O allow-procfs`.
- **A 10.7 client picks the post-quantum host key first.** On a server that has one, a first connection writes `MLDSA44-ED25519` into `known_hosts` (seen in our last step). With 10.6 it wrote ED25519. Some tools can't read that line: see our earlier lab, `labs/known-hosts-new-key-type`.

## Seen, not a test step
`ssh -V` of the signed `openssh-10.7p1.tar.gz` prints `OpenSSH_10.7p2`, both machines. The tarball's `version.h` says `SSH_PORTABLE "p2"`. The server's banner says `SSH-2.0-OpenSSH_10.7`.

## Not tested
PAM, Kerberos, FIDO keys, ssh-agent forwarding, ProxyJump, macOS, distribution packages (Debian, Ubuntu, Homebrew), and the security fixes themselves (checked by version only, as the notes describe them).

## Files
`check.sh` downloads and checks the tarballs, `inside.sh` builds and runs the steps. `evidence/run1` and `evidence/run2`: `results.tsv` is byte for byte the same; `query-diff.txt` lists the new algorithm names. Only times, ports and throwaway key fingerprints differ. The files were copied from the job logs, which cut each file at 20,000 bytes.
