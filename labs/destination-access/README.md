# destination-access — what RunReveal may do in your ClickHouse (scenario 6)

[English](#english) | [한국어](#한국어)

## English

A team that points RunReveal at its own ClickHouse asks two things first: what access does
RunReveal's user get, and does that access stay the same after the first connect? This lab reads
both from the destination service: `system.grants`, `system.role_grants` and `system.row_policies`
for the access, `system.tables` and `system.query_log` for what RunReveal changed later. It then
compares the grants with the list in RunReveal's own docs.

Run on 2026-12-06 (UTC).

- **Destination:** ClickHouse Cloud service in AWS `ap-northeast-2`, ClickHouse 26.8.1.969, 2 replicas.
  Connected through the ClickHouse Cloud sign-in on 2026-11-17 (the same workspace as the other labs).
- **RunReveal console:** build `830a73a` (shown in the console footer on 2026-12-06).
- **Sources:** RunReveal's own audit log and ClickHouse Cloud audit, as in the other labs.
- **Vendor doc compared:** [Connect Your Own ClickHouse Database](https://docs.runreveal.com/how-to-guides/connect-clickhouse-database), read 2026-12-06. Vendor claims are labelled as such.
- **Window for query_log:** 2026-11-28 to 2026-12-06.

| File | What |
|---|---|
| `queries.sql` | Queries 1 to 12, read-only, run as the service's admin user |
| `images/` | Console captures from our own workspace |

Workspace ids appear in role and policy names. They are shown here as `<ws>` (workspace) and
`<role>` (a RunReveal custom role).

### The user and its roles

RunReveal signs in as `runreveal` with a `sha256_password` and default role `runreveal_readwrite`
(query 1). Seven roles are granted to it; only `runreveal_readwrite` is a default role, and the
rest are switched on with `SET ROLE` per query (query 2).

<img src="images/02-destinations-list.webp" width="760" alt="RunReveal Destinations page: one ClickHouse Cloud destination named Seoul, active and default, and an Add Destination section with S3, Cloudflare R2 and ClickHouse cards" loading="lazy">

### Grants against the vendor doc

`runreveal_readwrite` and `runreveal_readonly` hold exactly the grants the vendor doc lists, no more
and no fewer (query 3). ClickHouse prints `GRANT S3` as `READ, WRITE ON S3`.

```text
GRANT ROLE ADMIN ON *.* TO runreveal_readwrite
GRANT CREATE ROLE, DROP ROLE ON * TO runreveal_readwrite
GRANT CREATE TEMPORARY TABLE ON *.* TO runreveal_readwrite WITH GRANT OPTION
GRANT READ, WRITE ON S3 TO runreveal_readwrite WITH GRANT OPTION
GRANT ALTER, CREATE TABLE, CREATE VIEW, DROP TABLE, DROP VIEW, CREATE ROW POLICY, ALTER ROW POLICY, DROP ROW POLICY ON runreveal.* TO runreveal_readwrite
GRANT SELECT, INSERT ON runreveal.* TO runreveal_readwrite WITH GRANT OPTION
GRANT SELECT ON system.data_skipping_indices TO runreveal_readwrite WITH GRANT OPTION
GRANT SELECT ON system.mutations TO runreveal_readwrite
GRANT SELECT ON system.numbers TO runreveal_readwrite WITH GRANT OPTION
GRANT SELECT ON runreveal.* TO runreveal_readonly
GRANT SELECT ON system.numbers TO runreveal_readonly
```

Outside the `runreveal` database, RunReveal's roles hold only these (query 4):

| Grant | Held by | Scope |
|---|---|---|
| `ROLE ADMIN`, `CREATE ROLE`, `DROP ROLE` | `runreveal_readwrite` | global |
| `CREATE TEMPORARY TABLE`, `READ`/`WRITE ON S3` | `runreveal_readwrite` (with grant option), `role_selector` | global |
| `SELECT` | `runreveal_readwrite`, `runreveal_readonly`, `role_selector` | `system.numbers`, `system.data_skipping_indices`, `system.mutations` |

- None of RunReveal's roles holds `CREATE DATABASE`, `DROP DATABASE`, `CREATE USER`, `ALTER USER`,
  `DROP USER`, `KILL QUERY` or `ALL` directly (query 5, zero rows). The positive control, the
  service's `default_role`, holds all six that exist on this service (query 6).
- `ROLE ADMIN` is the grant to read closely. In ClickHouse it "allows a user to assign and revoke any
  roles including those which are not assigned to the user with the admin option"
  ([GRANT, ClickHouse docs](https://clickhouse.com/docs/sql-reference/statements/grant), read
  2026-12-06). The vendor doc explains why RunReveal needs it: each workspace and custom role is a
  ClickHouse role, and creating a role does not let its creator grant it. A review of RunReveal's
  access should treat `ROLE ADMIN` on `*.*` as access to every role on the service, not as access
  to RunReveal's roles only.
- `S3` and `CREATE TEMPORARY TABLE` are global because ClickHouse has no database-scoped form of
  them (vendor doc).

### The roles RunReveal created

| Role | `SELECT` on `runreveal` objects | Other grants |
|---|---|---|
| `role_selector` | 156 objects | `CREATE TEMPORARY TABLE`, `READ`/`WRITE ON S3`, two `system` tables |
| `role_<ws>`, `role_<ws>_<role>`, `role_<ws>_async_reader`, `role_<ws>_views` | none directly | `SHOW DATABASES`; `role_<ws>` and `role_<ws>_<role>` inherit `role_selector` |
| `role_async_query_reader`, `role_metrics_reader`, `migration_read_role` | 1 table each | none |

(query 7)

### How workspaces are kept apart

There are 34 row policies in `runreveal` (queries 8 and 9).

| Filter | Policies | What it does |
|---|---|---|
| `workspaceID = '<ws>'` | 3 | One policy on the whole database for `role_<ws>`, plus `async_query_results` and `threat_feed_ips` |
| `workspaceID = ''` | 4 | The shared threat feed tables, readable by every workspace role |
| `1 = 0` | 25 | The custom role `<role>` sees nothing in those tables (logs, detections, errors, usage, and others) |
| `1 = 1` | 2 | `migration_read_role` and `role_metrics_reader` read their one table |

So a workspace is a ClickHouse role, a custom role in the RunReveal console is a second ClickHouse
role, and what each may read is a row policy, all inside the destination service.

### RunReveal keeps changing the schema

On 2026-11-18 `runreveal` held 171 objects ([schema-tour](../schema-tour/)). On 2026-12-06 it held
176: five views were added, all for new source types (query 10).

| Object | Engine | Created (UTC) |
|---|---|---|
| `chatgpt_compliance_logs` | View (`CREATE OR REPLACE`) | 2026-12-01 21:25 |
| `meter_logs` | View | 2026-12-01 21:25 |
| `aruba_central_logs`, `aruba_new_central_logs`, `vercel_activity_logs` | View | 2026-12-04 14:18 |

`query_log` shows the DDL and grants that came with them (queries 11 and 12). Counts are
`query_log` rows across both replicas, so a statement the Replicated database ran on each replica
counts twice.

| Day (UTC) | `Create` | `Grant` | What |
|---|---|---|---|
| 2026-11-30 | 12 | 8 | Migration bookkeeping only: `_runreveal_meta`, `migration_read_role`, `role_metrics_reader`, their row policies and grants, all `IF NOT EXISTS` |
| 2026-12-01 | 16 | 10 | The same, plus the two new views and `GRANT SELECT ... TO role_selector` |
| 2026-12-03 | 12 | 8 | Bookkeeping only |
| 2026-12-04 | 12 | 7 | Bookkeeping, plus three new views and their grants |

No `DROP`, `ALTER` or `RENAME` in the window. Each run also re-sent
`GRANT migration_read_role TO runreveal` and `GRANT role_metrics_reader TO runreveal`.

<img src="images/03-destination-panel.webp" width="760" alt="Seoul destination panel in RunReveal: storage used 338.4 KB, 5.4 MB uncompressed, 45,777 rows, database runreveal, ClickHouse version 26.8.1.969, and a table list led by threat_feed_ips and logs. Organization and service ids are blurred." loading="lazy">

The destination panel reads these numbers live from the service. The organization and service ids
are blurred.

### Checks

| Check | Expected | 2026-12-06 |
|---|---|---|
| Positive: the grants match the vendor's list | every documented grant present on the two roles | Pass: all 11 grant lines present |
| Negative: nothing beyond it on the two roles | no other grant on `runreveal_readwrite` / `runreveal_readonly` | Pass: none |
| Negative: no direct admin privilege on any RunReveal role | query 5 returns zero rows | Pass; control query 6 returns 6 rows on `default_role` |
| Positive: the schema changes after connect | new objects with a later `metadata_modification_time` and matching DDL in `query_log` | Pass: 5 views, 2026-12-01 and 2026-12-04 |

### What this means for a review

- RunReveal's user is not the service admin, but `ROLE ADMIN` on `*.*` lets it grant any role,
  including roles that carry admin privileges. Put the destination on a service that holds only
  RunReveal's data if that matters.
- The schema is RunReveal's. Expect new views and grants without notice when RunReveal ships new
  source types, and don't add your own objects to `runreveal`.
- Workspace isolation is ClickHouse row policies. Anyone with admin on the service can read every
  workspace.

### Not confirmed

- What resetting the user's password from the destination settings does to an existing user (the
  vendor doc says it repeats the setup steps). Not run.
- The "own database" connect path with a self-managed ClickHouse. This lab used the ClickHouse Cloud
  sign-in only.

## 한국어

RunReveal을 자기 ClickHouse에 붙이려는 팀은 먼저 두 가지를 묻습니다. RunReveal 사용자는 어떤 권한을
받는가, 그리고 그 권한은 처음 연결한 뒤에도 그대로인가. 이 실습은 둘 다 destination 서비스에서 직접
읽습니다. 권한은 `system.grants`, `system.role_grants`, `system.row_policies`로, 이후 RunReveal이 바꾼
것은 `system.tables`와 `system.query_log`로 봅니다. 그리고 권한을 RunReveal 문서의 목록과 비교합니다.

실행일은 2026-12-06(UTC)입니다.

- **destination:** AWS `ap-northeast-2`의 ClickHouse Cloud 서비스, ClickHouse 26.8.1.969, replica 2개.
  2026-11-17에 ClickHouse Cloud 로그인으로 연결(다른 실습과 같은 워크스페이스)
- **RunReveal 콘솔:** 빌드 `830a73a`(2026-12-06 콘솔 하단 표시)
- **소스:** 다른 실습과 같은 RunReveal 자체 audit 로그와 ClickHouse Cloud audit
- **비교한 벤더 문서:** [Connect Your Own ClickHouse Database](https://docs.runreveal.com/how-to-guides/connect-clickhouse-database), 2026-12-06 읽음. 벤더 주장은 그렇다고 표시합니다.
- **query_log 기간:** 2026-11-28 ~ 2026-12-06

| 파일 | 내용 |
|---|---|
| `queries.sql` | 쿼리 1~12, 읽기 전용, 서비스 admin 사용자로 실행 |
| `images/` | 우리 워크스페이스의 콘솔 캡처 |

역할과 정책 이름에 워크스페이스 ID가 들어 있습니다. 여기서는 `<ws>`(워크스페이스)와
`<role>`(RunReveal 커스텀 역할)로 바꿔 씁니다.

### 사용자와 역할

RunReveal은 `sha256_password`를 쓰는 `runreveal` 사용자로 접속하고, 기본 역할은 `runreveal_readwrite`
입니다(쿼리 1). 이 사용자에게 역할 7개가 부여돼 있습니다. 기본 역할은 `runreveal_readwrite` 하나이고,
나머지는 쿼리마다 `SET ROLE`로 켭니다(쿼리 2).

<img src="images/02-destinations-list.webp" width="760" alt="RunReveal Destinations 화면: Seoul이라는 ClickHouse Cloud destination 하나가 활성·기본이고, 아래 Add Destination에 S3, Cloudflare R2, ClickHouse 카드가 있다" loading="lazy">

### 권한과 벤더 문서 비교

`runreveal_readwrite`와 `runreveal_readonly`의 권한은 벤더 문서 목록과 정확히 같습니다. 더하지도
빼지도 않았습니다(쿼리 3). ClickHouse는 `GRANT S3`를 `READ, WRITE ON S3`로 출력합니다.

```text
GRANT ROLE ADMIN ON *.* TO runreveal_readwrite
GRANT CREATE ROLE, DROP ROLE ON * TO runreveal_readwrite
GRANT CREATE TEMPORARY TABLE ON *.* TO runreveal_readwrite WITH GRANT OPTION
GRANT READ, WRITE ON S3 TO runreveal_readwrite WITH GRANT OPTION
GRANT ALTER, CREATE TABLE, CREATE VIEW, DROP TABLE, DROP VIEW, CREATE ROW POLICY, ALTER ROW POLICY, DROP ROW POLICY ON runreveal.* TO runreveal_readwrite
GRANT SELECT, INSERT ON runreveal.* TO runreveal_readwrite WITH GRANT OPTION
GRANT SELECT ON system.data_skipping_indices TO runreveal_readwrite WITH GRANT OPTION
GRANT SELECT ON system.mutations TO runreveal_readwrite
GRANT SELECT ON system.numbers TO runreveal_readwrite WITH GRANT OPTION
GRANT SELECT ON runreveal.* TO runreveal_readonly
GRANT SELECT ON system.numbers TO runreveal_readonly
```

`runreveal` 데이터베이스 밖에서 RunReveal 역할이 가진 권한은 이것뿐입니다(쿼리 4).

| 권한 | 가진 역할 | 범위 |
|---|---|---|
| `ROLE ADMIN`, `CREATE ROLE`, `DROP ROLE` | `runreveal_readwrite` | 전역 |
| `CREATE TEMPORARY TABLE`, `READ`/`WRITE ON S3` | `runreveal_readwrite`(grant option 포함), `role_selector` | 전역 |
| `SELECT` | `runreveal_readwrite`, `runreveal_readonly`, `role_selector` | `system.numbers`, `system.data_skipping_indices`, `system.mutations` |

- RunReveal 역할 중 `CREATE DATABASE`, `DROP DATABASE`, `CREATE USER`, `ALTER USER`, `DROP USER`,
  `KILL QUERY`, `ALL`을 직접 가진 역할은 없습니다(쿼리 5, 0행). 대조군인 서비스의 `default_role`은 이 중
  서비스에 있는 6개를 모두 가집니다(쿼리 6).
- 눈여겨볼 권한은 `ROLE ADMIN`입니다. ClickHouse에서 이 권한은 admin option 없이 받은 역할을 포함해
  어떤 역할이든 부여하고 회수할 수 있게 합니다([GRANT, ClickHouse 문서](https://clickhouse.com/docs/sql-reference/statements/grant),
  2026-12-06 읽음). 벤더 문서는 RunReveal이 이 권한을 쓰는 이유를 이렇게 설명합니다. 워크스페이스와
  커스텀 역할이 각각 ClickHouse 역할이고, 역할을 만든다고 그 역할을 부여할 수 있게 되지는 않는다.
  RunReveal 권한을 검토할 때는 `*.*`의 `ROLE ADMIN`을 RunReveal 역할에 대한 권한이 아니라 서비스의
  모든 역할에 대한 권한으로 봐야 합니다.
- `S3`와 `CREATE TEMPORARY TABLE`은 ClickHouse에 데이터베이스 범위 형태가 없어서 전역입니다(벤더 문서).

### RunReveal이 만든 역할

| 역할 | `runreveal` 객체 `SELECT` | 그 밖의 권한 |
|---|---|---|
| `role_selector` | 156개 | `CREATE TEMPORARY TABLE`, `READ`/`WRITE ON S3`, `system` 테이블 2개 |
| `role_<ws>`, `role_<ws>_<role>`, `role_<ws>_async_reader`, `role_<ws>_views` | 직접 없음 | `SHOW DATABASES`. `role_<ws>`와 `role_<ws>_<role>`은 `role_selector`를 물려받음 |
| `role_async_query_reader`, `role_metrics_reader`, `migration_read_role` | 각 1개 | 없음 |

(쿼리 7)

### 워크스페이스를 나누는 방법

`runreveal`에 row policy가 34개 있습니다(쿼리 8, 9).

| 필터 | 정책 수 | 하는 일 |
|---|---|---|
| `workspaceID = '<ws>'` | 3 | `role_<ws>`에 데이터베이스 전체 정책 하나, 그리고 `async_query_results`, `threat_feed_ips` |
| `workspaceID = ''` | 4 | 공용 위협 피드 테이블. 모든 워크스페이스 역할이 읽음 |
| `1 = 0` | 25 | 커스텀 역할 `<role>`은 이 테이블들(logs, detections, 오류, 사용량 등)에서 아무것도 못 봄 |
| `1 = 1` | 2 | `migration_read_role`, `role_metrics_reader`가 각자 테이블 하나를 읽음 |

즉 워크스페이스는 ClickHouse 역할이고, RunReveal 콘솔의 커스텀 역할은 또 하나의 ClickHouse 역할이며,
각각 무엇을 읽는지는 row policy입니다. 모두 destination 서비스 안에 있습니다.

### RunReveal은 스키마를 계속 바꿉니다

2026-11-18에 `runreveal`의 객체는 171개였습니다([schema-tour](../schema-tour/)). 2026-12-06에는
176개입니다. 새 소스 유형용 view 다섯 개가 늘었습니다(쿼리 10).

| 객체 | 엔진 | 생성(UTC) |
|---|---|---|
| `chatgpt_compliance_logs` | View(`CREATE OR REPLACE`) | 2026-12-01 21:25 |
| `meter_logs` | View | 2026-12-01 21:25 |
| `aruba_central_logs`, `aruba_new_central_logs`, `vercel_activity_logs` | View | 2026-12-04 14:18 |

함께 들어온 DDL과 권한은 `query_log`에 있습니다(쿼리 11, 12). 숫자는 replica 두 개의 `query_log`
행이라, Replicated 데이터베이스가 replica마다 실행한 문장은 두 번 셉니다.

| 날짜(UTC) | `Create` | `Grant` | 내용 |
|---|---|---|---|
| 2026-11-30 | 12 | 8 | 마이그레이션 관리만: `_runreveal_meta`, `migration_read_role`, `role_metrics_reader`와 그 row policy·권한, 모두 `IF NOT EXISTS` |
| 2026-12-01 | 16 | 10 | 같은 것 + 새 view 두 개와 `GRANT SELECT ... TO role_selector` |
| 2026-12-03 | 12 | 8 | 관리만 |
| 2026-12-04 | 12 | 7 | 관리 + 새 view 세 개와 권한 |

기간 중 `DROP`, `ALTER`, `RENAME`은 없었습니다. 실행마다 `GRANT migration_read_role TO runreveal`과
`GRANT role_metrics_reader TO runreveal`도 다시 보냈습니다.

<img src="images/03-destination-panel.webp" width="760" alt="RunReveal의 Seoul destination 패널: 저장 338.4 KB, 비압축 5.4 MB, 45,777행, 데이터베이스 runreveal, ClickHouse 26.8.1.969, threat_feed_ips와 logs가 맨 위인 테이블 목록. 조직·서비스 ID는 흐리게 처리했다." loading="lazy">

destination 패널은 이 값을 서비스에서 실시간으로 읽습니다. 조직 ID와 서비스 ID는 흐리게 처리했습니다.

### 판정

| 판정 | 기대 | 2026-12-06 |
|---|---|---|
| Positive: 권한이 벤더 목록과 같다 | 문서의 모든 권한이 두 역할에 있다 | 통과: 권한 11줄 모두 있음 |
| Negative: 두 역할에 그 밖의 권한이 없다 | `runreveal_readwrite` / `runreveal_readonly`에 다른 권한 없음 | 통과: 없음 |
| Negative: RunReveal 역할에 admin 권한이 직접 없다 | 쿼리 5가 0행 | 통과. 대조 쿼리 6은 `default_role`에서 6행 |
| Positive: 연결 뒤에도 스키마가 바뀐다 | 나중 `metadata_modification_time`의 새 객체와 `query_log`의 대응 DDL | 통과: view 5개, 2026-12-01·2026-12-04 |

### 검토할 때의 의미

- RunReveal 사용자는 서비스 admin이 아닙니다. 하지만 `*.*`의 `ROLE ADMIN`으로 어떤 역할이든, admin
  권한이 든 역할도 부여할 수 있습니다. 이 점이 중요하다면 destination을 RunReveal 데이터만 있는 서비스에
  두세요.
- 스키마는 RunReveal 것입니다. RunReveal이 새 소스 유형을 내면 알림 없이 view와 권한이 늘어납니다.
  `runreveal`에 자기 객체를 넣지 마세요.
- 워크스페이스 분리는 ClickHouse row policy입니다. 서비스 admin은 모든 워크스페이스를 읽을 수 있습니다.

### 확인하지 못한 것

- destination 설정에서 사용자 비밀번호를 재설정하면 기존 사용자에 무슨 일이 생기는지(벤더 문서는 설정
  단계를 반복한다고 씀). 실행하지 않았습니다.
- self-managed ClickHouse로 "own database" 연결 경로. 이 실습은 ClickHouse Cloud 로그인만 썼습니다.
