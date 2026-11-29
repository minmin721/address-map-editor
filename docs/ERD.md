# ER 다이어그램 (ERD)

```mermaid
erDiagram
    workers ||--o{ districts : "담당"
    districts ||--o{ road_polygons : "포함"
    workers ||--o{ road_polygons : "수정"
    road_polygons }o--o{ road_centerlines : "road_type·road_no 짝"

    workers {
        bigserial id PK
        varchar name "작업자명"
        varchar role "WORKER / REVIEWER"
    }
    districts {
        bigserial id PK
        varchar name "시군구명"
        bigint worker_id FK
    }
    road_polygons {
        bigserial id PK
        varchar road_name "도로명"
        varchar district_name "행정구역(시·군·구)"
        varchar assigned_worker "담당 작업자"
        smallint walk "0 미완료 / 1 완료"
        boolean is_target "정비대상 여부"
        smallint road_type "도로 종류 1~4 (4=골목길)"
        varchar road_no "도로 고유 번호"
        varchar overlap_type "OVERLAY / ADJACENT (작업자 선택)"
        geometry geom "Polygon, SRID 4326"
        bigint version "낙관적 락"
        timestamp updated_at
    }
    road_centerlines {
        bigserial id PK
        varchar road_name "도로명"
        varchar district_name "행정구역(시·군·구)"
        smallint road_type "도로 종류 1~4 (4=골목길)"
        varchar road_no "도로 고유 번호"
        geometry geom "LineString, SRID 4326"
    }
```

| 테이블 | 역할 |
| --- | --- |
| `workers` | 작업자·검수자. `role`로 작업자(`WORKER`)와 검수자(`REVIEWER`)를 구분한다. |
| `districts` | 작업구역(시·군·구). 담당 작업자 한 명이 여러 구역을 맡는다. |
| `road_polygons` | 정비 대상 **실폭도로(면)**. 한 행이 `Polygon` 하나이며, `walk`(0 미완료 / 1 완료) 상태와 낙관적 락용 `version`을 가진다. `is_target`으로 이번 과업의 정비대상인지 구분하고, `road_type`(도로 종류 1~4)·`road_no`(도로 고유 번호)로 도로구간(선)과 짝을 짓고, `overlap_type`에 작업자가 고른 관계(중첩/인접)를 남긴다. |
| `road_centerlines` | **도로구간(선)**, `LineString`. 정비 대상이 아니라 실폭도로(면)와의 관계를 대조하는 기준 레이어다. `road_type`·`road_no`로 면과 짝을 이룬다. |

> **`road_type`·`road_no` 짝** — 도로 종류와 도로 고유 번호는 도로구간(선)이 가지고 있고, 작업 처음에 실폭도로(면)가 그 두 값을 **물려받는다**.
> 그래서 같은 도로의 면·선은 모두 같은 `road_no`를 가지며, 중앙분리대를 둔 북측·남측 차도처럼 한 도로에 선이 여럿이면 면 하나가 선 여러 개와 대조된다. 짝을 아직 만들지 않은 면은 두 값이 `NULL`이다.

> **Step 1 구현 범위** — Step 1의 `sql/01_schema.sql`은 `road_polygons`와 `road_centerlines` 두 테이블을 만든다. `districts`·`workers`는 각각 `district_name`·`assigned_worker` 컬럼으로 단순화해 `road_polygons` 안에 두고, 테이블 분리는 권한·배정을 다루는 Step 3(FR-09)에서 한다.
