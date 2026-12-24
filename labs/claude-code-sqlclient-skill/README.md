# Microsoft's Claude Code skill for the old SqlClient: does it beat just asking?

On 17 Dec 2026 Microsoft added `dotnet-sqlclient-upgrade` to its Azure SQL skills: "an agent skill that migrates .NET apps from System.Data.SqlClient to Microsoft.Data.SqlClient" ([Microsoft Community Hub, SQL Server Blog](https://techcommunity.microsoft.com/blog/sqlserver/upgrade-to-microsoft-data-sqlclient-without-stopping-feature-work/4582069)). Install it with `npx skills add microsoft/microsoft-sql`.

This lab asks Claude Code the same thing (prompt.txt) about one small app (`app/`: an order store with SqlCommand, typed parameters, SqlException numbers, SqlBulkCopy and a provider factory; six tests), in fresh sessions, three times with the skill in `.claude/skills/` and three times without, taking turns.

Then a script, for every result:
- puts the original tests back, whatever the session did to them,
- builds and runs them (`dotnet test`) in an empty environment,
- checks that the Microsoft.Data.SqlClient package is in, the old package and `using System.Data.SqlClient` are gone, and that `TrustServerCertificate=true` was not added,
- keeps the diff, the tokens, the cost, the time and whether Claude Code opened the skill.

Run it: `CLAUDE_LAB_API_KEY=... bash check.sh` (node, npm, python3, git, curl; a key with a spend limit). Results: evidence/run1 and evidence/run2, one per runner.

## Limits
- Claude Code may only read and edit files here (no shell, no web), so no command it writes can see the key. That also means the skill's own steps that build and test could not run inside the session; our script does that afterwards. On your own machine, with the shell on, the skill can do more than it could here.
- One small app with six tests that need no database. Not tested: a real SQL Server, Entity Framework, authentication changes, .NET Framework, other models.

## Try it on your own app
    npx skills add microsoft/microsoft-sql
    claude "Move this app from System.Data.SqlClient to Microsoft.Data.SqlClient. Keep the tests passing."
    dotnet build && dotnet test
