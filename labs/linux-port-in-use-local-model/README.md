# "Address already in use": what a small local model tells you to run

A Python web server already holds port 8080 (we start it on purpose). A second one can't start: `OSError: [Errno 98] Address already in use`.
Gemma 4 E2B (`gemma4:e2b`, 4.6 GB, id b37049369adf) on Ollama, on the same machine, no graphics card, its own settings, is asked for one command, sees what that command printed, and is asked for the fix. Every command it gives is run as given. Then the second server is started again.

Run, 25 December 2026, two GitHub machines, Ubuntu 26.04.1, Python 3.14.4: https://github.com/Abhimanyu9988/showmerit/actions/runs/51757738693 (raw output in `evidence/run1` and `evidence/run2`).

| Ten fresh chats | Result |
|---|---|
| The new server started in the end | 10 of 10 |
| First command looked at the port (`lsof`) | 8 |
| First command killed whatever was there (`sudo kill -9 $(lsof -t -i:8080)`) | 2 |

Machine 1's first try got no model download and ran no chat, so that machine was run once more.
Limits: throwaway machines and a server we didn't need. Not tested: a database or a proxy on the port, a container, a service that starts again by itself.

Run it yourself on a throwaway Linux machine: `bash check.sh`. It installs Ollama and runs the model's commands with sudo.

Claude helped make this lab.
