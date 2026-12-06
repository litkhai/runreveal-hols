-- destination-access: what RunReveal is allowed to do in the destination service.
-- Read-only. Run as the service's admin user (default) in the SQL console or clickhouse client.
-- Workspace ids appear in role and policy names; redact them before sharing output.

-- 1. The user RunReveal signs in as: auth type, allowed hosts, default roles.
SELECT name, auth_type, host_ip, host_names, default_roles_all, default_roles_list
FROM system.users
WHERE name = 'runreveal';

-- 2. Roles granted to that user (directly).
SELECT granted_role_name, with_admin_option, granted_role_is_default
FROM system.role_grants
WHERE user_name = 'runreveal'
ORDER BY granted_role_name;

-- 3. Grants of the two roles the vendor doc tells you to create.
SHOW GRANTS FOR runreveal_readwrite;
SHOW GRANTS FOR runreveal_readonly;

-- 4. Every grant held by a RunReveal role that is not scoped to the runreveal database.
--    This is the part a security review asks about: privileges on *.* or on system tables.
SELECT role_name, access_type, database, table, grant_option
FROM system.grants
WHERE role_name IN (SELECT name FROM system.roles)
  AND (role_name LIKE 'runreveal%' OR role_name LIKE 'role\_%' OR role_name = 'migration_read_role')
  AND (database IS NULL OR database != 'runreveal')
ORDER BY role_name, access_type, database, table;

-- 5. Privileges an admin holds directly, held by any RunReveal role. Expect zero rows.
--    (ROLE ADMIN in query 4 is the indirect path; see the README.)
SELECT role_name, access_type, database
FROM system.grants
WHERE (role_name LIKE 'runreveal%' OR role_name LIKE 'role\_%' OR role_name = 'migration_read_role')
  AND access_type IN ('ALL', 'ACCESS MANAGEMENT', 'CREATE USER', 'ALTER USER', 'DROP USER',
                      'CREATE DATABASE', 'DROP DATABASE', 'KILL QUERY');

-- 6. Positive control for query 5: the service's default_role holds them (expect rows).
SELECT access_type, count() AS grants
FROM system.grants
WHERE role_name = 'default_role'
  AND access_type IN ('ALL', 'ACCESS MANAGEMENT', 'CREATE USER', 'ALTER USER', 'DROP USER',
                      'CREATE DATABASE', 'DROP DATABASE', 'KILL QUERY')
GROUP BY access_type
ORDER BY access_type;

-- 7. Roles RunReveal created, with how many tables each may SELECT.
SELECT r.name AS role,
       countIf(g.access_type = 'SELECT' AND g.database = 'runreveal') AS select_on_runreveal,
       groupUniqArrayIf(g.access_type, g.database IS NULL OR g.database != 'runreveal') AS other_grants
FROM system.roles AS r
LEFT JOIN system.grants AS g ON g.role_name = r.name
WHERE r.name LIKE 'runreveal%' OR r.name LIKE 'role\_%' OR r.name = 'migration_read_role'
GROUP BY r.name
ORDER BY r.name;

-- 8. Row policies in the runreveal database: how workspaces are kept apart.
SELECT short_name, table, select_filter, is_restrictive, apply_to_list
FROM system.row_policies
WHERE database = 'runreveal'
ORDER BY table, short_name;

-- 9. Row policies grouped by filter.
SELECT select_filter, count() AS policies, groupUniqArray(table) AS tables
FROM system.row_policies
WHERE database = 'runreveal'
GROUP BY select_filter;

-- 10. Objects in runreveal, and the ones whose definition changed recently.
SELECT engine, count() AS objects
FROM system.tables
WHERE database = 'runreveal'
GROUP BY engine
ORDER BY objects DESC;

SELECT name, engine, metadata_modification_time
FROM system.tables
WHERE database = 'runreveal'
ORDER BY metadata_modification_time DESC
LIMIT 15;

-- 11. DDL and grants RunReveal sent in the last 8 days, one row per day and statement kind.
SELECT toDate(event_time) AS day, query_kind, count() AS statements
FROM clusterAllReplicas(default, merge('system', '^query_log'))
WHERE user = 'runreveal'
  AND event_date >= today() - 8
  AND type = 'QueryFinish'
  AND query_kind IN ('Create', 'Grant', 'Drop', 'Alter', 'Rename')
GROUP BY day, query_kind
ORDER BY day, query_kind;

-- 12. The statements themselves, normalized (ids become ?).
SELECT toDate(event_time) AS day, query_kind,
       substring(normalizeQuery(query), 1, 90) AS statement, count() AS n
FROM clusterAllReplicas(default, merge('system', '^query_log'))
WHERE user = 'runreveal'
  AND event_date >= today() - 8
  AND type = 'QueryFinish'
  AND query_kind IN ('Create', 'Grant', 'Drop', 'Alter', 'Rename')
GROUP BY day, query_kind, statement
ORDER BY day, query_kind, statement;
