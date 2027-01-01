# An expired S3 link, and a small free model asked about it

A presigned S3 link, made on purpose for 60 seconds, is opened again after 70. The error is `AccessDenied`, `Request has expired`. Gemma 4 E2B (Ollama, on the same machine, its own settings) is asked what to run first, then for the new Python line. Its commands and lines run as given, four new chats on each of two GitHub machines.

- The link lives on Versity S3 Gateway v1.12.0, an open-source S3-compatible server in Docker, so nobody needs an AWS account. $0.
- Real Amazon S3 is asked once with an expired link signed with the example key from AWS's docs: the same code and message.
- TEST 1: the model's first command. TEST 2: its new line, and the new link must still open at least 70 seconds later.
- `bash check.sh` runs all of it on a throwaway machine (it installs Ollama).

Not tested: a link made with our own AWS account, temporary credentials (AWS: such a link ends when they do), other models.

The first run of this lab (53138673344) is not used: our script took the model's quote of our old line for its new line. `lab.py` now skips our own line.

Run 53140472337 asked the model (chats in `chats/`). Its TEST 2 cut two of the eight new lines short at a bracket inside a comment, our script's mistake. `replay.py` runs all eight saved lines whole.
