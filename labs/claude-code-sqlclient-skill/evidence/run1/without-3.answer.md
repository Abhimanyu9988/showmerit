I moved the app to Microsoft.Data.SqlClient, but **I haven't built it or run the tests**, because I had no way to run commands here.

- **Package and code:** `System.Data.SqlClient` 4.9.1 is replaced by `Microsoft.Data.SqlClient` 7.0.1, with the `using` lines updated. I couldn't check that version against NuGet, so run `dotnet test` to confirm it restores and passes. The tests are unchanged.
- **Provider name:** it's still `"System.Data.SqlClient"`, so existing config files keep working, though it now points to the new driver.
- **Encryption:** the new driver encrypts by default, so `Db.ConnectionString` and `Db.Open` set `Encrypt=false` to keep the old behaviour (`Open` only when the string doesn't specify it). If your servers have trusted certificates, removing these overrides is safer.
- **Remaining differences:**
  - Connections created through `DbProviderFactories` with your own connection string skip that override, so add `Encrypt=false` there if needed.
  - If a server forces encryption, the new driver checks its certificate even with `Encrypt=false`, so an untrusted certificate would make the connection fail.