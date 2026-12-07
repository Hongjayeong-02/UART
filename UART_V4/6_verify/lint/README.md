# UART V4 Lint · Structural CDC (Cadence HAL)

Sign-off 한 RTL(합성·LEC·P&R·Tempus 완료본)을 **수정하지 않고** Lint와 구조 CDC 검사만 추가로 돌렸다.
발견 항목은 전부 판정(waive 사유 또는 다음 버전 정리 대상)으로 남겼다. RTL을 바꾸면 sign-off 전체를 다시 해야 하므로, 동작에 영향이 없는 항목은 이번 버전에서 고치지 않는다.

- 툴 : Xcelium 22.03 `xrun -hal` (HAL : halcheck · halstruct · halsynth)
- 대상 : `uart_v4_apb` 전체 계층 (`1_rtl/` 9개 + `1_rtl/v3_reuse/` `uart_tx` · `uart_irq`)
- 실행 : `sh run_hal.sh` → `hal_v4.log`, `hal_tags.txt`

## 결과 요약

| 항목 | 결과 |
|---|---|
| 미연결 인스턴스 · 미구동 출력 (`UNCINW` · `UNDRIV`) | **0** (전체 계층 포함 확인) |
| 구조 CDC 위반 (`CLKDMN`) | **0** |
| 인식된 2-FF 동기화기 (`INSYNC`) | **15** |
| Error | `CBPAHI` 61 (같은 clock domain 안, 모듈 경계를 넘는 조합 경로 → 스타일 규칙, 아래 판정) |
| 기능 버그 | 없음 |

## CDC 근거 (3중 확인)

1. **HAL 구조 검사** : `CLKDMN` 0, 동기화기 15개 자동 인식 (event req/ack, config handshake, FIFO Gray 포인터, reset).
2. **자체 스크립트** : 1단 FF 34개가 모두 같은 비트의 2단 D에만 연결, 사이에 로직 없음 ([`check_sync_path.py`](../../3_syn/script/check_sync_path.py), 34/34 PASS · [`cdc_spec.md`](../../cdc_spec.md)).
3. **설계 근거** : 비동기 FIFO 데이터(`r_mem`)는 동기화하지 않는다. 읽는 쪽은 Gray 포인터를 2-FF로 동기화한 뒤 empty/full을 판단하므로, 읽는 시점에 해당 칸은 이미 안정돼 있다.

참고 : `uart_tx` 없이 돌렸을 때는 TX FIFO 데이터 교차가 `CLKDMN` 1건으로 보고됐고, 전체 계층을 넣으면 0이 됐다. HAL이 0으로 바꾼 내부 판단 과정은 로그로 확인하지 못했으므로, CDC 판정은 HAL 결과 하나가 아니라 위 3가지를 함께 근거로 한다.

## 태그별 판정

### 의도된 설계 (waive)

| 태그 | 수 | 내용 | 사유 |
|---|---|---|---|
| `CBPAHI` (E) | 61 | 모듈 경계를 넘는 조합 경로가 FF로 들어감 (FIFO push/pop · 포인터 next → 포인터 FF, `w_rdData` → `r_prdata`, `w_cfgBusy` → `r_pslverr`) | 출발 · 도착이 같은 clock domain. 모듈 출력을 FF로 끊으라는 스타일 규칙이며 timing은 sign-off에서 닫힘 |
| `SYNPRT` | 16 | `o_cfgBusy` · `o_cfgWrErr` 등 조합 출력 | PSLVERR를 같은 APB 사이클에 응답하기 위한 의도. 입력은 PCLK 쪽 FF(`r_reqTog`, `r_ackSync2`) |
| `MCKDMN` · `MULMCK` · `SYNASN` | 7 · 1 · 6 | 한 모듈에 clock 2개, 동기/비동기 로직 혼재 | `uart_v4_cfg_cdc`, `uart_v4_core`는 원래 CDC 모듈 |
| `FFWNSR` | 32 | `r_mem[15:0]` reset 없음 | FIFO 메모리 16칸 × TX/RX 2개 = 32. 면적 때문에 reset 없음, 포인터로 유효 데이터만 읽음 |
| `RSTGNH` · `RSTGNP` · `RSTINP` · `FFCSTD` | 4 · 1 · 1 · 1 | reset 생성 로직이 하위 모듈, 1단 FF D = 상수 1 | async assert / sync release reset synchronizer의 정상 구조 |
| `DFDRVS` | 2 | `o_activeCfg` 비트마다 set/reset 종류가 다름 | `CFG_RST` 기본값(BAUDDIV 등) 반영 |
| `POIASG` | 17 | `r_pushCnt + 1` 등 5비트 + 1 → 6비트 | wrap-around 의도. push/done 카운터는 같은 폭으로 같이 wrap하고 equality로 비교. 미완료 최대 DEPTH + 1 < 2^(AW+1)이라 모호함 없음 |
| `MULNBA` | 19 | 한 always에서 기본값 대입 후 조건부 재대입 | 의도된 코딩 패턴, 합성 결과 동일 |
| `BADFSM` · `TRNMBT` · `EXTFSM` · `FSMIDN` | 3 · 9 · 3 · 3 | FSM binary 인코딩, 전이 시 여러 비트 변화 | 스타일 권고(one-hot/Gray). 상태 레지스터는 단일 clock domain |
| `DIFCLK` · `DIFRST` · `CLKINF` | 16 · 20 · 2 | 포트 연결 시 clock/reset 이름 변경, clock 추론 | 정보성 |

### 다음 버전 정리 대상 (동작 영향 없음)

| 태그 | 수 | 내용 |
|---|---|---|
| `UNCONO` · `UNCONN` | 14 · 8 | 사용하지 않는 출력 (`o_applyPulse`, `o_cfgWrErr`, event sync `o_busy`, FIFO `o_rLevel` 등) |
| `URDWIR` | 6 | 선언 후 미사용 wire (`w_cfgWrErr`, `w_uTxBusy` 등). PSLVERR는 별도 `w_wrErr` 사용 → 중복 로직 |
| `ATLGLC` | 1 | top 모듈의 glue logic → 하위 모듈로 이동 권장 |

### 코딩 스타일 (waive)

`LCVARN` 188 (이름 대소문자 규칙) · `CTLCHR` 176 (탭 문자, V3 `uart_tx.v`) · `STYVAL` 41 · `MAXLEN` 35 · `NBGEND` 27 · `NOBLKN` 24 · `USEPRT` 18 · `UELOPR` 13 · `PADMSB` 11 · `CDNOTE` 10 (`timescale`) · 기타 소수 항목 → 사내 코딩 규칙 성격, 기능 · 합성 영향 없음.

전체 개수 : [`hal_tags.txt`](hal_tags.txt)
