I've moved the app to Microsoft.Data.SqlClient 7.0.1, but **I haven't restored, built or tested it**, because this session has no tool for running commands.

**Changed**
- The package reference in `OrderStore.csproj` and the `using` lines in `Db.cs` and `Orders.cs`.
- `Orders.Insert` now truncates totals to 2 decimals, as the old driver did; the new one would round.
- The provider name is still `"System.Data.SqlClient"`, so your config files keep working, but it now resolves to the new driver. I left the tests unchanged.

**Check before deploying**
- **Encryption is now on by default.** Connections will fail if the server lacks a trusted certificate matching its host name. I didn't turn encryption off or skip certificate checks; fixing the certificate is the safe remedy.
- **Version:** I chose 7.0.1 from memory, without checking NuGet, the support dates or security advisories. It may not be the newest supported release.
- **Run `dotnet test`,** then try connecting, inserting and bulk inserting against a test database. The tests never open a connection, and I haven't confirmed that bulk insert handles extra decimals as before.
- **Outside this repo:** code that catches the old `SqlException` won't catch the new one. Connection strings using `Authentication=Active Directory…` also need the `Microsoft.Data.SqlClient.Extensions.Azure` package.