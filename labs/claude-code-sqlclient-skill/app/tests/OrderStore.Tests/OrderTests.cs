using System.Data;
using System.Data.Common;
using OrderStore;
using Xunit;

// These tests use only the app and plain ADO.NET types, so they don't change when the driver does.
public class OrderTests
{
    static DbConnection Unopened()
    {
        Db.RegisterProvider();
        var c = DbProviderFactories.GetFactory(Db.ProviderName).CreateConnection()!;
        c.ConnectionString = Db.ConnectionString("db.example.internal", "shop", "app");
        return c;
    }

    [Fact]
    public void ConnectionStringKeepsServerDatabaseUserAndTimeout()
    {
        var b = new DbConnectionStringBuilder { ConnectionString = Db.ConnectionString("db.example.internal", "shop", "app", 7) };
        Assert.Equal("db.example.internal", b["Data Source"]);
        Assert.Equal("shop", b["Initial Catalog"]);
        Assert.Equal("app", b["User ID"]);
        Assert.Equal("7", b["Connect Timeout"].ToString());
        Assert.Equal("OrderStore", b["Application Name"]);
    }

    [Fact]
    public void ProviderGivesASqlConnection()
    {
        using var c = Unopened();
        Assert.EndsWith("SqlConnection", c.GetType().Name);
        Assert.Equal(ConnectionState.Closed, c.State);
    }

    [Fact]
    public void FindByIdUsesATypedParameter()
    {
        using var c = Unopened();
        using var cmd = Orders.FindById(c, 42);
        var p = cmd.Parameters["@id"];
        Assert.Equal(DbType.Int32, p.DbType);
        Assert.Equal(42, p.Value);
        Assert.Contains("WHERE Id = @id", cmd.CommandText);
    }

    [Fact]
    public void InsertKeepsDecimalPrecision()
    {
        using var c = Unopened();
        using var cmd = Orders.Insert(c, new Order(7, "Ana", 1234.56m));
        var total = cmd.Parameters["@total"];
        Assert.Equal(DbType.Decimal, total.DbType);
        Assert.Equal((byte)10, total.Precision);
        Assert.Equal((byte)2, total.Scale);
        Assert.Equal(100, cmd.Parameters["@customer"].Size);
    }

    [Fact]
    public void PlainErrorsAreNotDuplicateKeys()
    {
        Assert.False(Orders.IsDuplicateKey(new InvalidOperationException("no")));
    }

    [Fact]
    public void TableHasTheOrderColumns()
    {
        var t = Orders.ToTable(new[] { new Order(1, "Ana", 10m), new Order(2, "Ben", 20.5m) });
        Assert.Equal(new[] { "Id", "Customer", "Total" }, t.Columns.Cast<DataColumn>().Select(x => x.ColumnName));
        Assert.Equal(2, t.Rows.Count);
    }
}
