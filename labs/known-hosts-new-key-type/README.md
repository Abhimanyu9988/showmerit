# One new line in known_hosts: which tools then refuse the whole file?

19 December 2026, two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/50515648904

`ssh-mldsa44-ed25519` is the post-quantum SSH host key type of OpenSSH 10.6. gitlab.com has such a host key. We put one line of that type, for a different server, into `known_hosts` and then connected to a server with an ordinary ed25519 key.

| Tool | Old lines only | One new line for another server | That server with its ed25519 line only |
|---|---|---|---|
| OpenSSH 10.6, 10.0 (Debian 13), 9.6 (Ubuntu 24.04) | works | works | works |
| Argo CD 3.5.13 and 3.6.7 | works | **every SSH repository fails** | works |
| Argo CD 3.7.0-rc1 | works | works | works |
| Flux 2.10.2 (GitRepository over SSH) | works | **fails** | works |
| rclone 1.76.1 (sftp with `known_hosts_file` set) | works | **fails** | works |
| Podman 6.2.1 (remote over SSH) | works | **fails** | works |
| Kopia 0.23.1 (sftp) | works | **fails** | works |

Argo CD's message: `knownhosts: /app/config/ssh/ssh_known_hosts:25: ssh: unknown key algorithm: ssh-mldsa44-ed25519`

## Argo CD, step by step
- Two repositories on two servers with old keys, plus one over HTTPS. After the new line was in `argocd-ssh-known-hosts-cm`, both SSH apps went to `Unknown` with a `ComparisonError`. The HTTPS app stayed `Synced`. Nothing was restarted.
- A commit pushed after that was not deployed. The old value stayed in the cluster until the line was gone.
- Renewing only GitLab's own lines with `ssh-keyscan gitlab.com` (OpenSSH 10.6) does the same, because the output now has the new line.
- `ssh-keyscan ... | argocd cert add-ssh --batch` is refused on 3.5.13 and 3.6.7, so no line of that server gets in and nothing else breaks. 3.7.0-rc1 takes both lines.
- The files that Argo CD ships don't have the line.
- Way out: take out the `ssh-mldsa44-ed25519` line and keep that server's ed25519 line. With `ssh-keyscan`, add `-t ed25519`. The waiting commit was deployed after that.

## How the line gets into a normal `~/.ssh/known_hosts`
With OpenSSH 10.6 and default settings, one login to a server that has both keys added the second line by itself, when the file already had the ed25519 line. The first connection with an empty file wrote only ed25519. For gitlab.com we didn't log in, so whether it happens there isn't tested.

## Not tested
A login at GitLab, the Argo CD web page for certificates, other Flux controllers, Argo CD Image Updater, macOS, hf.co (its host keys couldn't be read from the runner).

## Files
`check.sh` is the whole lab, `evidence/run1` and `evidence/run2` the results. `argocd-cli.txt` differs between the two only in a time stamp and the order of two lines. Already reported by others: golang/go 82871 (the cause), rclone 10576, Podman 30558.
