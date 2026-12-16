---
description: Publish your ShowMerit Claude card now and get its link (add "export" to include your claude.ai history)
---

Run this shell command and show me its output, then give me the card link it prints:

`npx -y github:Abhimanyu9988/showmerit#claude-card --yes`

If I wrote "export" after the command ($ARGUMENTS), add ` --export` to the end, which reads my claude.ai data export zip from Downloads. If it says no export was found, tell me how to get one: claude.ai on the web or Claude Desktop, Settings > Privacy > Export data, then download the zip from the email.

If it says the GitHub CLI isn't signed in, tell me to run `gh auth login` and then this command again. Don't change any files.
