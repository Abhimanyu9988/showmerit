# Amazon Linux 2023 and CVE-2026-145930: how to see that the fix is really running

Boots Amazon's own KVM image of the release before the fix, runs the command from the advisory, reboots, and reads what dnf says at each step. No exploit code. Needs Docker and KVM.

```bash
bash check.sh   # about 10 minutes
```
