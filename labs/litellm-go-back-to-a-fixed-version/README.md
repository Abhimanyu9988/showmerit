# Going back from LiteLLM 1.114.2 and keeping the December fixes

Some people went back to an older LiteLLM after the security update because it felt slower. Four version lines have the fixes: 1.108.33, 1.112.9, 1.113.7, and 1.114.1 or newer. This lab checks if the three older ones start on a database that 1.114.2 has already used.

Run on 19 December 2026, 14:38 to 14:45 UTC, on two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/50499928840

Each time: `litellm-database:v1.110.4` on an empty PostgreSQL 17, then 1.114.2, then the older fixed version, then 1.114.2 again, all on the same database with the same master key and salt key.

- 1.113.7, 1.112.9 and 1.108.33 all started and ran no migration.
- Keys made on 1.110.4 and on 1.114.2 worked on them, and a key made after going back worked when 1.114.2 came back.
- The image tag `lts` was 1.108.33 that day.

Not tested: speed, spend and budgets, teams and users, a database with real data, features that only exist in the newer version, several proxies at once. The chat calls used LiteLLM's `mock_response`, so no model was asked.
