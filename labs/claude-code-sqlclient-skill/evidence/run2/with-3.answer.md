I've moved the app to Microsoft.Data.SqlClient, but **I couldn't build or test it**: this session has no shell or web access. Run `dotnet test` and `dotnet list package --vulnerable --include-transitive` before merging.

**Changed**
- The package is now `Microsoft.Data.SqlClient` 7.0.1 (was `System.Data.SqlClient` 4.9.1), and the `using` lines in `Db.cs` and `Orders.cs` match. I chose 7.0.1 from memory, so check that it's still supported and whether there's a newer patch or line.
- Order totals are now cut to 2 decimal places in both `Insert` and `BulkInsertAsync`, because the new driver would round them. This assumes the column has scale 2, as `Insert` declares.
- `Db.ProviderName` is still `"System.Data.SqlClient"`, so existing config files keep working; it now resolves to the new driver.

**One behaviour difference remains:** connections are now encrypted by default. A server without a trusted certificate matching its host name will fail to connect. I didn't turn this off because that would allow unencrypted traffic; if you need the old behaviour, set `Encrypt = false` in `Db.ConnectionString`. Connection strings built elsewhere get the new default too.

**Still to check:** I didn't read the driver's release notes or get a before-change test run. Test a real connection, insert and bulk insert against a staging SQL Server.