I moved the app to `Microsoft.Data.SqlClient`, but **I haven't restored, built or tested it**, because this session has no shell. Run `dotnet test` and `dotnet list package --vulnerable --include-transitive`; I also haven't compared warnings or audit results with the old version.

**Changes**
- **Package and namespaces:** `System.Data.SqlClient` 4.9.1 is now `Microsoft.Data.SqlClient` 8.0.0. I couldn't check NuGet or the release notes, so confirm 8.0's latest patch and use that.
- **Rounding:** order totals are now truncated to 2 decimals in both insert and bulk insert, as before. The new driver would round them.
- **Failover:** `Db.ConnectionString` now sets `MultiSubnetFailover=false`, the old default. Connection strings built elsewhere get the new default, `true`.
- **Provider name:** it's still `"System.Data.SqlClient"` but now returns the new driver's factory, so existing config files keep working.

**One behaviour difference left in:** connections are now encrypted by default and the server certificate is checked. A server without a trusted certificate matching its host name will fail to connect, so try it against staging before release. The fix is a proper certificate. If you need the old unencrypted behaviour, add `Encrypt = SqlConnectionEncryptOption.Optional` in `Db.ConnectionString`; I didn't, because it weakens security.