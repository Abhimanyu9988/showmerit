# A Lambda that succeeds and answers null

A Node.js handler starts a request and never returns it. Lambda ends with no error and the answer is `null`. We made the mistake on purpose, asked ChatGPT twice (two temporary chats, same two prompts, `chatgpt-chat1.md` and `chatgpt-chat2.md`) and ran its fix.

- Runs in AWS's own Lambda container image, `public.ecr.aws/lambda/nodejs:24`, with its Runtime Interface Emulator. Not in an AWS account, $0.
- `broken/`: the mistake. `fixed/`: ChatGPT's answer, pasted as given.
- `bash check.sh` with Docker. GitHub Actions runs it on two machines.

Not tested: a deployed function, callback-style handlers (the Node.js 24 runtime no longer supports them, says AWS), other runtimes, a Lambda behind API Gateway. A handler can answer `null` for other reasons too; this lab shows one.
