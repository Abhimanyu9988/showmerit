I moved the app to Microsoft.Data.SqlClient, but **I couldn't build or run the tests** because I have no way to run commands here. Please run `dotnet test`.

- **Package and imports:** `System.Data.SqlClient` 4.9.1 is now `Microsoft.Data.SqlClient` 6.1.4 (version chosen from memory, not checked against NuGet), and the `using` lines in `Db.cs` and `Orders.cs` match.
- **Encryption:** the new driver encrypts by default. To keep the old behaviour, `Db.ConnectionString` now sets `Encrypt=false`, and `Db.Open` does the same for strings that don't specify `Encrypt`.
- **Provider name:** `Db.ProviderName` is still `"System.Data.SqlClient"`, since your config files use it; it now resolves to the new driver. The tests are unchanged.
- **One gap:** a connection made directly through `DbProviderFactories` with your own string skips that default, so add `Encrypt=false` there if the server needs it.