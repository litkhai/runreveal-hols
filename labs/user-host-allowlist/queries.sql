-- user-host-allowlist: restrict the runreveal user to the addresses it connects from.
-- Run as the service's admin user. Steps 2, 5 and 8 change the user; the rest are read-only.
-- Replace <ip-1>, <ip-2>, <ip-3> with the addresses from query 1. Never commit them.

-- 1. Addresses RunReveal connected from in the last 7 days, with query kinds.
SELECT IPv6NumToString(address) AS address, groupUniqArray(query_kind) AS kinds, count() AS queries,
       min(event_time) AS first, max(event_time) AS last
FROM clusterAllReplicas(default, merge('system', '^query_log'))
WHERE user = 'runreveal' AND event_date >= today() - 7 AND type = 'QueryFinish'
GROUP BY address
ORDER BY queries DESC;

-- 2. Restrict the user. Note the time: it starts the window.
ALTER USER runreveal HOST IP '<ip-1>', '<ip-2>', '<ip-3>';

-- 3. The user now: host_ip lists only those addresses.
SELECT name, host_ip, host_names, default_roles_list FROM system.users WHERE name = 'runreveal';

-- 4. Negative control: a throwaway user with the same host list cannot sign in from the
--    operator's address, and can once the list is lifted. Run the two logins from clickhouse client.
CREATE USER rr_hostcheck IDENTIFIED BY '<random password>' HOST IP '<ip-1>', '<ip-2>', '<ip-3>';
--    clickhouse client --secure --host <service> --user rr_hostcheck --password ... -q 'SELECT 1'
--    → AUTHENTICATION_FAILED
ALTER USER rr_hostcheck HOST ANY;
--    the same login → 1
DROP USER rr_hostcheck;

-- 5. During the window: what RunReveal sent, from which addresses (set the window start).
SELECT query_kind, count() AS queries, uniqExact(address) AS addresses,
       countIf(position(client_name, 'workspace-') > 0) AS from_console,
       min(event_time) AS first, max(event_time) AS last
FROM clusterAllReplicas(default, merge('system', '^query_log'))
WHERE user = 'runreveal' AND event_time >= '<window start>' AND type = 'QueryFinish'
GROUP BY query_kind;

-- 6. During the window: sign-ins and refusals for the user.
SELECT type, count() AS sessions, uniqExact(client_address) AS addresses,
       min(event_time) AS first, max(event_time) AS last
FROM clusterAllReplicas(default, system.session_log)
WHERE user = 'runreveal' AND event_time >= '<window start>'
GROUP BY type;

-- 7. Exceptions RunReveal hit during the window (expect none).
SELECT type, exception_code, count()
FROM clusterAllReplicas(default, merge('system', '^query_log'))
WHERE user = 'runreveal' AND event_time >= '<window start>' AND type != 'QueryFinish' AND type != 'QueryStart'
GROUP BY type, exception_code;

-- 8. Restore.
ALTER USER runreveal HOST ANY;
SELECT name, host_ip FROM system.users WHERE name = 'runreveal';
