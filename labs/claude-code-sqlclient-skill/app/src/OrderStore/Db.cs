using System.Data;
using System.Data.Common;
using System.Data.SqlClient;

namespace OrderStore;

// A small order store that talks to SQL Server through ADO.NET.
public static class Db
{
    // The provider name our config files use.
    public const string ProviderName = "System.Data.SqlClient";

    public static void RegisterProvider() =>
        DbProviderFactories.RegisterFactory(ProviderName, SqlClientFactory.Instance);

    public static string ConnectionString(string server, string database, string user, int timeoutSeconds = 5)
    {
        var b = new SqlConnectionStringBuilder
        {
            DataSource = server,
            InitialCatalog = database,
            UserID = user,
            IntegratedSecurity = false,
            ConnectTimeout = timeoutSeconds,
            ApplicationName = "OrderStore",
        };
        return b.ConnectionString;
    }

    public static DbConnection Open(string connectionString)
    {
        var c = new SqlConnection(connectionString);
        c.Open();
        return c;
    }
}
