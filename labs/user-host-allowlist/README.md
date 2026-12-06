# user-host-allowlist — limit the RunReveal user to its addresses (scenario 7)

[English](#english) | [한국어](#한국어)

## English

A team that lets RunReveal into its ClickHouse wants the RunReveal login to work only from
RunReveal. [data-path](../data-path/) showed where RunReveal connects from: EC2 addresses in AWS
`us-east-2`. This lab limits the `runreveal` user to those addresses for 30 minutes and checks that
ingest and the console keep working.

The service-wide IP access list was left at "Anywhere". The destination in this lab is a shared lab
service that other clients reach from addresses that change, so narrowing the whole service would
have cut them off. A ClickHouse user's `HOST` clause applies to that user only. On a service that
holds only RunReveal's data, the service IP access list does the same job for every user; that was
not run here.

Run on 2026-12-06 (UTC).

- **Destination:** ClickHouse Cloud service in AWS `ap-northeast-2`, ClickHouse 26.8.1.969, 2 replicas.
- **RunReveal console:** build `830a73a`.
- **Sources:** RunReveal's own audit log and ClickHouse Cloud audit, plus the threat feed RunReveal writes on its own.
- **Window:** 2026-12-06 10:49:51 to 11:20:10 UTC (30 minutes).
- **Allowed addresses:** the three addresses `runreveal` used in the previous 7 days, all in the
  `us-east-2` EC2 prefixes `3.14.0.0/15` and `3.16.0.0/14`. The addresses are not committed.

| File | What |
|---|---|
| `queries.sql` | Steps 1 to 8; steps 2, 4 and 8 change users, the rest are read-only |
| `images/` | SQL console and RunReveal console captures |

### Steps

1. **Find the addresses** (query 1). In the 7 days before the run, `runreveal` connected from three
   addresses: two in `3.16.0.0/14` (inserts and console queries) and one in `3.14.0.0/15` (inserts).
2. **Restrict the user** at 10:49:51 UTC, from `clickhouse client` as the admin user:
   `ALTER USER runreveal HOST IP '<ip-1>', '<ip-2>', '<ip-3>'`. Before the change `host_ip` was
   `['::/0']` (any address).
3. **Check the user** (query 3): `host_ip` holds the three addresses. The SQL console capture masks
   them to the first two octets.

   <img src="images/01-host-restricted.webp" width="760" alt="ClickHouse Cloud SQL console: query on system.users for runreveal shows sha256_password, host_ip masked to 3.16.x.x and 3.1…, default role runreveal_readwrite, 28 successful logins and 0 failed logins since the restriction" loading="lazy">

4. **Negative control** (query 4). A throwaway user `rr_hostcheck` with the same host list could not
   sign in from the operator's address: `Code: 516 … AUTHENTICATION_FAILED`. After
   `ALTER USER rr_hostcheck HOST ANY` the same login returned `1`. The user was dropped.
   ClickHouse reports a host mismatch as a generic authentication failure; the message does not say
   the address was refused.
5. **Use the console during the window.** Opening the Destinations page and the destination panel
   sent 10 `SELECT`s and 18 `SET`s from one allowed address, all finished. The destination
   errors page showed none.

   <img src="images/02-no-errors-during-window.webp" width="760" alt="RunReveal Destination Errors page during the window: No destination errors found for the last 24 hours" loading="lazy">

6. **Read the window** (queries 5 to 7) at 11:19:53 UTC.
7. **Restore** at about 11:20:10 UTC from the SQL console: `ALTER USER runreveal HOST ANY`.

   <img src="images/03-restore-host-any.webp" width="760" alt="ClickHouse Cloud SQL console: ALTER USER runreveal HOST ANY, result ALTER succeeded" loading="lazy">

8. **Check the restore**: `host_ip` is `['::/0']` again, and no login failed during the window.

   <img src="images/04-restored.webp" width="760" alt="ClickHouse Cloud SQL console: runreveal host_ip is ::/0, default role runreveal_readwrite, logins_failed_in_window 0, at 2026-12-06 11:20:23 UTC" loading="lazy">

   <img src="images/05-no-errors-last-hour.webp" width="760" alt="RunReveal Destination Errors page after the restore: No destination errors found for the last hour, 07:20 to 08:20 PM local time" loading="lazy">

### What the destination saw in the window

| What | Count | Addresses | First / last (UTC) |
|---|---|---|---|
| `session_log` `LoginSuccess` | 276 | 3 | 10:51:41 / 11:15:10 |
| `session_log` `LoginFailure` | 0 | — | — |
| `Insert` into `threat_feed_ips` | 7 (26,348 rows) | 1 | 10:52:27 / 11:17:11 |
| `Insert` into `logs` (and its 13 MV targets) | 2 (60 rows) | 1 (the same as the threat feed) | in the window |
| `Select` and `Set` from the console (`workspace-…` client) | 10 and 18 | 1 | 10:51:41 / 10:52:15 |
| Queries that ended in an exception | 0 | — | — |

`LoginSuccess` came from all three allowed addresses. No login failed for `runreveal` in the
7 days before the run either, so no fourth address was refused in the window.

### Checks

| Check | Expected | 2026-12-06 |
|---|---|---|
| Positive: RunReveal works from the allowed addresses | inserts and console queries finish during the window | Pass: 9 inserts, 28 console queries, 0 exceptions |
| Negative: the host list refuses other addresses | the throwaway user with the same list cannot sign in from the operator's address | Pass: `AUTHENTICATION_FAILED`; signs in after `HOST ANY` |
| No address outside the list was needed | zero `LoginFailure` for `runreveal` in the window | Pass: 0 |

### What it means

- A `HOST IP` list on the RunReveal user works with the addresses `query_log` shows. Build the list
  from at least a week of `query_log`, and watch `system.session_log` for `LoginFailure` afterwards.
- RunReveal does not publish its egress addresses in the docs read for these labs. A list built from
  observation breaks when RunReveal adds an address; `session_log` is where that shows first.
- 30 minutes covers only the addresses that were active. A week-long run would say more.

### Not confirmed

- Whether resetting the user's password from the RunReveal destination settings keeps the `HOST`
  clause. The vendor doc says the reset repeats the setup steps. Not run.
- What RunReveal does with events while the destination refuses it (buffering, retry, loss). Not run.
- The service-wide IP access list on a dedicated service. Not run.

## 한국어

RunReveal을 자기 ClickHouse에 들이는 팀은 RunReveal 로그인이 RunReveal에서만 되기를 원합니다.
[data-path](../data-path/)에서 RunReveal이 어디서 접속하는지 봤습니다. AWS `us-east-2`의 EC2 주소입니다.
이 실습은 `runreveal` 사용자를 그 주소로만 30분 동안 제한하고, 그동안 수집과 콘솔이 계속 동작하는지
확인합니다.

서비스 전체의 IP access list는 "Anywhere"로 두었습니다. 이 실습의 destination은 공용 실습 서비스이고,
다른 클라이언트가 바뀌는 주소로 접속합니다. 서비스 전체를 좁히면 그 클라이언트들이 끊깁니다. ClickHouse
사용자의 `HOST` 절은 그 사용자에게만 적용됩니다. RunReveal 데이터만 있는 서비스라면 서비스 IP access
list가 모든 사용자에 같은 일을 하지만, 여기서는 실행하지 않았습니다.

실행일은 2026-12-06(UTC)입니다.

- **destination:** AWS `ap-northeast-2`의 ClickHouse Cloud 서비스, ClickHouse 26.8.1.969, replica 2개
- **RunReveal 콘솔:** 빌드 `830a73a`
- **소스:** RunReveal 자체 audit 로그와 ClickHouse Cloud audit, 그리고 RunReveal이 스스로 쓰는 위협 피드
- **기간:** 2026-12-06 10:49:51 ~ 11:20:10 UTC(30분)
- **허용 주소:** 직전 7일 동안 `runreveal`이 쓴 주소 세 개. 모두 `us-east-2` EC2 대역 `3.14.0.0/15`,
  `3.16.0.0/14` 안입니다. 주소 자체는 커밋하지 않습니다.

| 파일 | 내용 |
|---|---|
| `queries.sql` | 단계 1~8. 단계 2, 4, 8은 사용자를 바꾸고 나머지는 읽기 전용 |
| `images/` | SQL 콘솔과 RunReveal 콘솔 캡처 |

### 단계

1. **주소 찾기**(쿼리 1). 실행 전 7일 동안 `runreveal`은 주소 세 개에서 접속했습니다. `3.16.0.0/14`
   안의 두 개(insert와 콘솔 쿼리)와 `3.14.0.0/15` 안의 한 개(insert)입니다.
2. **사용자 제한** 10:49:51 UTC, admin 사용자로 `clickhouse client`에서:
   `ALTER USER runreveal HOST IP '<ip-1>', '<ip-2>', '<ip-3>'`. 바꾸기 전 `host_ip`는 `['::/0']`(모든 주소)였습니다.
3. **사용자 확인**(쿼리 3): `host_ip`에 주소 세 개가 들어 있습니다. SQL 콘솔 캡처에서는 앞 두 자리만 보이게 가렸습니다.

   <img src="images/01-host-restricted.webp" width="760" alt="ClickHouse Cloud SQL 콘솔: runreveal의 system.users 조회 결과. sha256_password, host_ip는 3.16.x.x 등으로 가림, 기본 역할 runreveal_readwrite, 제한 이후 로그인 성공 28건, 실패 0건" loading="lazy">

4. **Negative 대조군**(쿼리 4). 같은 host 목록을 가진 임시 사용자 `rr_hostcheck`는 운영자 주소에서
   로그인하지 못했습니다: `Code: 516 … AUTHENTICATION_FAILED`. `ALTER USER rr_hostcheck HOST ANY` 뒤에는
   같은 로그인이 `1`을 돌려줬습니다. 사용자는 지웠습니다. ClickHouse는 host 불일치를 일반 인증 실패로
   알리고, 주소가 거부됐다고 말하지 않습니다.
5. **기간 중 콘솔 사용.** Destinations 화면과 destination 패널을 여니 허용 주소 하나에서 `SELECT` 10건,
   `SET` 18건이 들어왔고 모두 끝났습니다. destination 오류 화면에는 오류가 없었습니다.

   <img src="images/02-no-errors-during-window.webp" width="760" alt="기간 중 RunReveal Destination Errors 화면: 최근 24시간 No destination errors found" loading="lazy">

6. **기간 읽기**(쿼리 5~7) 11:19:53 UTC.
7. **복원** 11:20:10 UTC 무렵, SQL 콘솔에서 `ALTER USER runreveal HOST ANY`.

   <img src="images/03-restore-host-any.webp" width="760" alt="ClickHouse Cloud SQL 콘솔: ALTER USER runreveal HOST ANY 실행, 결과 ALTER succeeded" loading="lazy">

8. **복원 확인**: `host_ip`가 다시 `['::/0']`이고, 기간 중 로그인 실패는 없었습니다.

   <img src="images/04-restored.webp" width="760" alt="ClickHouse Cloud SQL 콘솔: runreveal host_ip ::/0, 기본 역할 runreveal_readwrite, logins_failed_in_window 0, 2026-12-06 11:20:23 UTC" loading="lazy">

   <img src="images/05-no-errors-last-hour.webp" width="760" alt="복원 뒤 RunReveal Destination Errors 화면: 최근 1시간 No destination errors found, 현지 시각 오후 7:20~8:20" loading="lazy">

### 기간 중 destination이 본 것

| 항목 | 건수 | 주소 | 처음 / 마지막(UTC) |
|---|---|---|---|
| `session_log` `LoginSuccess` | 276 | 3 | 10:51:41 / 11:15:10 |
| `session_log` `LoginFailure` | 0 | — | — |
| `threat_feed_ips` `Insert` | 7(26,348행) | 1 | 10:52:27 / 11:17:11 |
| `logs`(와 MV 대상 13개) `Insert` | 2(60행) | 1(위협 피드와 같은 주소) | 기간 안 |
| 콘솔(`workspace-…` 클라이언트)의 `Select`, `Set` | 10, 18 | 1 | 10:51:41 / 10:52:15 |
| 예외로 끝난 쿼리 | 0 | — | — |

`LoginSuccess`는 허용 주소 세 개 모두에서 왔습니다. 실행 전 7일 동안도 `runreveal`의 로그인 실패는
없었으니, 기간 중 거부된 네 번째 주소는 없습니다.

### 판정

| 판정 | 기대 | 2026-12-06 |
|---|---|---|
| Positive: 허용 주소에서 RunReveal이 동작한다 | 기간 중 insert와 콘솔 쿼리가 끝난다 | 통과: insert 9건, 콘솔 쿼리 28건, 예외 0 |
| Negative: host 목록이 다른 주소를 거부한다 | 같은 목록의 임시 사용자가 운영자 주소에서 로그인 못 함 | 통과: `AUTHENTICATION_FAILED`, `HOST ANY` 뒤 로그인됨 |
| 목록 밖 주소가 필요하지 않았다 | 기간 중 `runreveal`의 `LoginFailure` 0 | 통과: 0 |

### 무슨 뜻인가

- RunReveal 사용자에 `HOST IP` 목록을 걸면 `query_log`에 보이는 주소로 동작합니다. 목록은 최소 일주일치
  `query_log`로 만들고, 그 뒤에는 `system.session_log`의 `LoginFailure`를 지켜보세요.
- 이번에 읽은 문서에는 RunReveal의 송신 주소가 공개돼 있지 않습니다. 관측으로 만든 목록은 RunReveal이
  주소를 늘리면 깨지고, 그 신호는 `session_log`에 먼저 나옵니다.
- 30분은 그 시간에 쓰인 주소만 덮습니다. 일주일 동안 걸어 두면 더 많이 알 수 있습니다.

### 확인하지 못한 것

- RunReveal destination 설정에서 비밀번호를 재설정해도 `HOST` 절이 남는지. 벤더 문서는 재설정이 설정
  단계를 반복한다고 씁니다. 실행하지 않았습니다.
- destination이 RunReveal을 거부하는 동안 RunReveal이 이벤트를 어떻게 하는지(버퍼, 재시도, 유실). 실행하지 않았습니다.
- 전용 서비스에서 서비스 전체 IP access list. 실행하지 않았습니다.
