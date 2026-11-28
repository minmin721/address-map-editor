# ER 다이어그램 (ERD)

> 오픈소스 웹 GIS 도로 형상 정비 플랫폼 · PostgreSQL 17 + PostGIS 3.7 (`gis_db`)
> 이 다이어그램은 [`sql/01_schema.sql`](../sql/01_schema.sql)의 DDL과 1:1로 일치합니다.

```mermaid
erDiagram
    road_segments ||--o{ road_edit_history : "1개 구간에 여러 수정 이력 (ON DELETE CASCADE)"

    road_segments {
        bigserial id PK "구간 고유번호"
        varchar road_name "VARCHAR(200) 도로명, NOT NULL"
        varchar district_name "VARCHAR(100) 행정구역 시·구, NOT NULL"
        varchar assigned_worker "VARCHAR(100) 담당 작업자, NULL이면 미배정"
        varchar status "VARCHAR(20) TODO / IN_PROGRESS / DONE, 기본 TODO"
        geometry geom "MultiPolygon, SRID 4326, NOT NULL"
        bigint version "수정 횟수(낙관적 락용), 기본 0"
        timestamp created_at "등록 시각, 기본 now()"
        timestamp updated_at "마지막 수정 시각, 기본 now()"
    }

    road_edit_history {
        bigserial id PK "이력 고유번호"
        bigint road_segment_id FK "road_segments.id, NOT NULL, ON DELETE CASCADE"
        varchar editor_name "VARCHAR(100) 수정한 작업자, NOT NULL"
        geometry before_geom "수정 전 형상, 최초 등록이면 NULL"
        geometry after_geom "수정 후 형상"
        varchar action_type "VARCHAR(20) SHAPE_EDIT / STATUS_CHANGE / REVIEW, NOT NULL"
        text note "메모 (선택)"
        timestamp created_at "기록 시각, 기본 now()"
    }
```

## 테이블 역할

| 테이블 | 역할 |
| --- | --- |
| `road_segments` | 정비 대상 도로 구간 한 건. 도로 경계면(`MultiPolygon`, SRID 4326)과 도로명·행정구역·담당자·작업 상태(`TODO` → `IN_PROGRESS` → `DONE`)를 가진다. |
| `road_edit_history` | 구간에 딸린 변경 이력. 누가·언제·어떤 작업(`SHAPE_EDIT` / `STATUS_CHANGE` / `REVIEW`)을 했는지 Before/After 형상 스냅샷과 메모로 남긴다. |

## 관계

- `road_segments` **1 : N** `road_edit_history` — 한 구간에 여러 이력이 쌓이고, 구간이 삭제되면 이력도 함께 삭제된다(`ON DELETE CASCADE`).
- `version`은 수정 시 `WHERE version = ?`로 비교하는 낙관적 락(동시 수정 충돌 방지)용이다.
