I moved the app to Microsoft.Data.SqlClient, but **I haven't built it or run the tests**, because I had no way to run commands here. Run `dotnet test` to confirm.

- **Package:** replaced `System.Data.SqlClient` 4.9.1 with `Microsoft.Data.SqlClient` 6.1.1 and updated the `using` lines. I picked that version from memory, so check NuGet for a newer one.
- **Encryption:** the new driver encrypts by default. To keep the old behaviour, `Db.ConnectionString` now sets `Encrypt` to optional, and `Db.Open` does the same for strings that don't mention it.
- **One gap:** connections created through `DbProviderFactories` with a hand-written string that omits `Encrypt` will now require encryption. This can fail against a server without a trusted certificate; add `Encrypt=False` to such strings.
- **Provider name:** `Db.ProviderName` is still `"System.Data.SqlClient"` because your config files use it. It now maps to the new driver.

I didn't change the tests. Turning encryption on with a trusted server certificate would be a worthwhile separate change.