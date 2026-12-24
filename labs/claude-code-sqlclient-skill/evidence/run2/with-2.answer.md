I moved the app to Microsoft.Data.SqlClient, but **I couldn't restore, build or test it** because I had no shell in this session. Please run `dotnet test` and `dotnet list package --vulnerable --include-transitive`.

**Changes**
- **Package and namespaces:** `System.Data.SqlClient` 4.9.1 is now `Microsoft.Data.SqlClient` 8.0.0. I couldn't check NuGet or the release notes, so confirm that 8.0.0 is the latest supported patch.
- **Rounding:** the new driver rounds extra decimal places where the old one cut them off, so `Insert` and `BulkInsertAsync` now truncate `Total` to 2 places first.
- **Failover:** `Db.ConnectionString` sets `MultiSubnetFailover=false` to keep the old default. Connection strings built elsewhere get 8.0's new default, `true`, unless they set it.
- **Provider name:** it's still `"System.Data.SqlClient"` so your config files keep working, but it now returns the new driver.

**One behaviour difference remains:** connections are now encrypted by default. A server without a trusted certificate matching its host name will fail to connect. I didn't turn encryption off or skip certificate checks. Before release, test a real connection, insert and bulk insert in staging.

Also check any outside code that passes in `System.Data.SqlClient` connections or catches its `SqlException`, as neither works with the new driver. If any connection string uses `Authentication=Active Directory...`, you'll also need the `Microsoft.Data.SqlClient.Extensions.Azure` package.