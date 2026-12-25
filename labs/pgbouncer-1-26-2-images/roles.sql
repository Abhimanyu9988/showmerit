-- Login roles whose password is missing or expired. Run as a superuser, in any database of the server.
SELECT rolname,
       CASE WHEN rolpassword IS NULL THEN 'no password' ELSE 'expired ' || rolvaliduntil::date END AS why
FROM pg_authid
WHERE rolcanlogin AND (rolpassword IS NULL OR rolvaliduntil < now())
ORDER BY 1;
