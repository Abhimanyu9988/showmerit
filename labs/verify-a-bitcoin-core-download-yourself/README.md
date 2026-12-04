# Verify a Bitcoin Core download yourself: three fakes and the check that caught each

Downloads Bitcoin Core 31.1 (Linux x86_64), `SHA256SUMS` and `SHA256SUMS.asc` from bitcoincore.org inside a throwaway
Debian container, imports the builder keys from github.com/bitcoin-core/guix.sigs, and runs `sha256sum --check` and
`gpg --verify` on the real release and on three fakes:

| Case | What changed |
| --- | --- |
| 1 | nothing (the real release) |
| 2 | one byte in the program |
| 3 | case 2 plus `SHA256SUMS` edited to the new hash, with the real signature file |
| 4 | the edited list signed by a new key named "Bitcoin Core (release signing key)", key not imported |
| 5 | case 4 after importing that key |

```bash
bash check.sh            # needs Docker; VERSION=30.2 bash check.sh for another release
```

Output in `evidence/local/`: `run.log`, `results.tsv`, `real-signers.tsv` (fingerprints and names of the real
signatures), `key-check.tsv` (whether the signing keys are in guix.sigs/builder-keys). Nothing is installed or run.
`evidence/run1` and `run2` are two runs on separate GitHub-hosted runners (workflow `lab-docker.yml`).
