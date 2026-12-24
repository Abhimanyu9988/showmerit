using System.Data;
using System.Data.Common;
using System.Data.SqlClient;

namespace OrderStore;

public record Order(int Id, string Customer, decimal Total);

public static class Orders
{
    public static DbCommand FindById(DbConnection connection, int id)
    {
        var cmd = new SqlCommand("SELECT Id, Customer, Total FROM dbo.Orders WHERE Id = @id", (SqlConnection)connection);
        cmd.Parameters.Add("@id", SqlDbType.Int).Value = id;
        return cmd;
    }

    public static DbCommand Insert(DbConnection connection, Order order)
    {
        var cmd = new SqlCommand("INSERT INTO dbo.Orders (Id, Customer, Total) VALUES (@id, @customer, @total)", (SqlConnection)connection);
        cmd.Parameters.Add("@id", SqlDbType.Int).Value = order.Id;
        cmd.Parameters.Add("@customer", SqlDbType.NVarChar, 100).Value = order.Customer;
        var total = cmd.Parameters.Add("@total", SqlDbType.Decimal);
        total.Precision = 10;
        total.Scale = 2;
        total.Value = order.Total;
        return cmd;
    }

    // 2627 and 2601: SQL Server's numbers for a duplicate key.
    public static bool IsDuplicateKey(Exception ex) =>
        ex is SqlException sql && (sql.Number == 2627 || sql.Number == 2601);

    public static DataTable ToTable(IEnumerable<Order> orders)
    {
        var t = new DataTable("Orders");
        t.Columns.Add("Id", typeof(int));
        t.Columns.Add("Customer", typeof(string));
        t.Columns.Add("Total", typeof(decimal));
        foreach (var o in orders) t.Rows.Add(o.Id, o.Customer, o.Total);
        return t;
    }

    public static async Task BulkInsertAsync(DbConnection connection, IEnumerable<Order> orders)
    {
        using var bulk = new SqlBulkCopy((SqlConnection)connection) { DestinationTableName = "dbo.Orders", BatchSize = 500 };
        await bulk.WriteToServerAsync(ToTable(orders));
    }
}
