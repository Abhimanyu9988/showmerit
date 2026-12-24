I moved the app to Microsoft.Data.SqlClient, but **I couldn't restore, build or test it**, because this session has no shell. Run `dotnet test` before relying on it.

- **Package and namespaces:** `System.Data.SqlClient` 4.9.1 is now `Microsoft.Data.SqlClient` 7.1.0. I couldn't check NuGet, so confirm the latest supported patch; a newer major line may also exist, and I haven't reviewed its release notes.
- **Encryption:** the connection string builder now sets `Encrypt=Optional` to keep the old behaviour. To harden it, remove that line once your server has a trusted certificate.
- **Decimals:** I turned on the process-wide `TruncateScaledDecimal` switch in `Orders`, so extra decimal places are still truncated rather than rounded.
- **Provider name:** it's still `"System.Data.SqlClient"`, so existing config files keep working, though it now resolves to the new driver.
- **Still different:** connection strings built elsewhere without `Encrypt` will now require encryption. If your server forces encryption, its certificate may now be validated even with `Optional`. Any caller catching the old `SqlException` or casting to old driver types needs updating.