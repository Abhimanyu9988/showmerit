I've moved the app to Microsoft.Data.SqlClient, but **I haven't built it or run the tests** because I had no way to run commands here. Run `dotnet test` to check.

- **Package:** `System.Data.SqlClient` 4.9.1 is replaced by `Microsoft.Data.SqlClient` 6.1.4. I picked that version from memory, so check that it restores.
- **Code:** I updated the `using` lines in `Db.cs` and `Orders.cs`. The tests are unchanged.
- **Encryption:** the new driver encrypts by default, so `Db.ConnectionString` now sets `Encrypt = Optional` to keep the old behaviour. Switching to mandatory encryption would be safer once your server has a certificate that clients trust.
- **Provider name:** `Db.ProviderName` is still `"System.Data.SqlClient"` because your config files use it. It now resolves to the new driver.
- **Other connection strings:** any that don't come from `Db.ConnectionString`, such as ones in config files, now encrypt by default. Add `Encrypt=False` to them if they need the old behaviour.