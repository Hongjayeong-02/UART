# UART V4 — Dual-Clock APB UART (CDC)

V3 UART를 **APB 클럭(PCLK)과 UART 클럭(UART_CLK)이 완전히 비동기**인 구조로 확장한 버전.
사양과 결정 기록(D1~D26), 검증 기록은 [`cdc_spec.md`](cdc_spec.md)에 있다.

## 구조

| 경계를 넘는 것 | 방식 |
|---|---|
| TX / RX 데이터 | Async FIFO, depth 16 (Gray pointer + 2-FF synchronizer) |
| CTRL / BAUDDIV 설정 | PCLK 쪽 SW 레지스터 snapshot + req/ack toggle handshake. 적용은 UART_CLK 쪽에서 TX/RX idle일 때만 |
| 오류 이벤트 (parity, frame, overflow) | event synchronizer 3개 |
| STATUS TX_BUSY | PCLK push 카운터 vs UART_CLK 완료 카운터(Gray, 2-FF sync) 비교 |
| Reset | 외부 `rst_n` 하나, 도메인마다 reset synchronizer (async assert, sync deassert) |

- 설정 쓰기 중(CFG_BUSY=1) 들어온 CTRL/BAUDDIV 쓰기는 거절하고 PSLVERR=1 (D4, D10)
- **모든 APB 출력은 레지스터.** write 에러는 SETUP에서 판단하고, 같은 판단으로 응답(PSLVERR)과 쓰기 enable을 함께 막는다 (D24) → 입력→출력 조합 경로 없음

## 결과 (PCLK 10 ns, UART_CLK 20.833 ns)

| 단계 | 결과 |
|---|---|
| RTL 시뮬레이션 | V3 regression (같은 / 분리된 clock) 33 + 33 checks, APB CDC TB 2개 clock 비율 × STRICT_APB_ERR 0·1 × 43 checks (P11 9개 포함, P10·P11은 내부 신호를 보는 RTL 전용 → GLS 미포함), 단위 TB 5종 PASS ([`2_tb/sim_results.txt`](2_tb/sim_results.txt)) |
| SV 랜덤 회귀 | 설정 12 형식 × TX/RX/오류 주입/overflow/설정 거절을 매 반복 무작위로 조합, scoreboard + APB/IRQ/X 규칙 7개 + 카운터 기능 커버리지. Xcelium 시드 8 × 40 iteration **8/8 PASS**, checks 978,471, 커버리지 시드 합집합 100 %, 버그 주입 3종 모두 검출. 실습 서버 라이선스가 class · queue를 막아 struct + `$urandom_range`로 작성 ([`2_tb/sv/`](2_tb/sv)) |
| SETUP/ACCESS 경계 | P10: CFG_BUSY가 SETUP 끝 edge에서는 1, ACCESS에서는 0인 cycle을 찾아 쓰기 → 거절 확인. 수정 전 RTL에서는 FAIL (구분력 확인) |
| TX FIFO full | P11: 느린 TX에 연속 쓰기 → 17개 수락 후 거절, PSLVERR는 STRICT일 때 거절된 쓰기에만 1. full이 SETUP 끝 edge에서 1, ACCESS에서 0인 cycle에 쓰기 → STRICT=0 수락 / STRICT=1 거절(SETUP 결정)로 PSLVERR와 실제 수락 여부가 항상 일치. 수락된 byte만 loopback으로 순서대로 한 번씩 돌아옴. ACCESS full 검사나 SETUP 결정을 뺀 RTL에서는 FAIL (구분력 확인) |
| 합성 (Genus) | 위반 0, I2O 경로 없음, latch 0, CDC `set_max_delay 10 ns` worst 9.110 / 8.940 ns |
| Synchronizer 구조 | 1단 flop 34개 모두 같은 비트 2단 D에 직결, 사이 로직·fanout 없음 ([`check_sync_path.py`](3_syn/script/check_sync_path.py)) |
| Lint · 구조 CDC (HAL) | 전체 계층 미연결 0, CDC 위반(CLKDMN) 0, 2-FF 동기화기 15개 인식, Error는 같은 domain 안 모듈 경계 조합 경로(CBPAHI) 스타일 규칙뿐 → 태그별 판정 ([`6_verify/lint/`](6_verify/lint)) |
| LEC (Conformal) | RTL ↔ 합성 PASS (Equivalent 629, Unreachable 19 = 상수 상위 read data 16 + 미사용 출력 3), 합성 ↔ P&R PASS (629, unmapped 0) |
| P&R (Innovus, floorplan u80) | setup WNS 3.689 ns, hold WNS 6 ps (SDC hold uncertainty 50 ps 적용 후), 위반 0, CTS skew group 2개, CDC worst 8.738 / 8.525 ns, checkPlace · DRC 0, die 105.8 × 105.6 µm |
| Post-layout GLS | SS/FF SDF × PCLK 100 / 13.5 MHz (UART_CLK 48 MHz) **25/25 PASS × 4**, SDFINF 0. timing violation은 synchronizer 1단 비동기 샘플링과 async reset assert 순간(reset flop)으로 모두 분류 ([`5_gls/gls_results.txt`](5_gls/gls_results.txt)) |

Tempus signoff STA (SI on, SPEF 주석 100 %) : setup **+3.693** / hold **+0.006 ns**, CDC +8.739 / +8.525 ns, Violated 0으로 Innovus와 4 ps 이내다. untested는 reset 핀 · 상수 `o_prdata[31:16]` · CDC hold false path · reset 동기화기뿐이다 ([`6_verify/sta_tempus/`](6_verify/sta_tempus)).

## Floorplan sweep

| util / margin | die (µm²) | setup / hold WNS | 위반 | 비고 |
|---|---|---|---|---|
| 0.60 / 15 µm | 16626 | 3.624 ns / 5 ps | 0 | 이전 기준 |
| 0.70 / 10 µm | 12476 | 3.685 ns / 5 ps | 0 | |
| **0.80 / 10 µm** | **11172 (−33 %)** | 3.689 ns / 6 ps | 0 | **현재 기준** |
| 0.90 / 10 µm | 10171 | 3.644 ns / −11 ps | hold 10 | 실제 density 95 %, hold buffer 넣을 자리 없음 (max density 초과) |

결과 표: [`4_pnr/floorplan_sweep/`](4_pnr/floorplan_sweep). V3에 같은 sweep을 하면 0.70부터 pin 45개가 한 변에 다 들어가지 않아 `clk`, `i_pwdata[0]` pin이 배치되지 않는 문제가 있었고, pin 간격 2 → 1 µm로 해결했다 (`sweep_v3.txt`의 `_p1`).

## fmax 탐색 (합성만)

같은 RTL · 스크립트에서 PCLK 주기만 바꿔 Genus 합성 11 run. SDC 는 변수 하나 (PCLK 주기) 로 I/O delay 40 % 와 CDC max_delay = min(PCLK, UART_CLK) 가 따라 바뀐다. UART_CLK 20.833 ns 고정.

| PCLK | R2R | I2R | R2O | cell area µm² |
|---|---|---|---|---|
| 10 ns | +7.526 | +4.188 | +5.244 | 5,862.9 |
| 5 ns | +2.660 | +1.002 | +2.239 | 5,859.8 |
| 3 ns | +0.734 | +0.013 | +1.039 | 5,865.6 |
| 2.5 ns | +0.194 | +0.002 | +0.739 | 5,930.7 |
| **1.8 ns** | +0.003 | **0.000** | +0.316 | 5,962.2 |
| 1.6 ns | +0.004 | −0.032 (2 path) | +0.207 | 6,198.4 |
| 1.5 ns | +0.001 | −0.053 (2 path) | +0.135 | 6,272.0 (+7.0 %) |

- 합성 기준 한계 ≈ **1.8 ns (≈ 556 MHz)**. 먼저 깨지는 것은 내부 R2R 이 아니라 I2R 2 path : `i_paddr[7]` → `txFifo o_full_reg` / `rxFifo o_empty_reg` (APB 주소 decode → FIFO full/empty 다음 상태).
- 3 ns 까지 면적 변화가 없고, 2.5 ns 부터 셀을 키워 버틴다.
- 한계는 입력 delay 40 % 가정에 묶여 있다. P&R 은 하지 않았다 (sign-off 기준은 10 ns).
- 전체 11 점 : [`3_syn/fmax_summary.txt`](3_syn/fmax_summary.txt), 스크립트 `3_syn/script/run_syn_v4_fmax_*.tcl`, SDC `3_syn/cons/uart_v4_fmax_*.sdc`, 리포트 `3_syn/reports_fmax/`.

## Static IR drop (Voltus)

u80 ChipFinish 기준. block 이라 PAD 가 없어 core ring Metal8 중심 (net 당 2 개) 을 전압원으로 두었다 (상위 전원망이 ring 에 붙는다는 가정). V3 와 같은 방법으로 작업 서버에서 netlist · DEF · SPEF 를 만들고 수업 서버 Voltus 에서 분석 ([`4_pnr/ir/`](4_pnr/ir)).

| 항목 | 값 |
|---|---|
| 조건 | static, vectorless (input activity 0.2), PCLK 10 ns, SS view |
| 전력 / 정적 전류 | 0.139 mW / 154 µA |
| VSS drop 최대 / 평균 | 68.5 µV / 28.7 µV (threshold 90 mV 대비 0.08 %) |
| VDD drop 최대 | 53.3 µV |
| layer 별 (VSS 최대) | Metal9 20.6 → Metal8 30.5 → Metal2 50.5 → Metal1 rail 68.5 µV |

drop 의 약 절반이 Metal1 rail (stripe 사이 30 µm 구간) 에서 생긴다. block 전류가 작아 전원망 여유가 매우 크다. dynamic IR · EM 은 보지 않았다.

## GLS에서 찾은 TB 문제

UART_CLK을 멈췄다가 다시 켤 때 TB가 `w_uclk = r_uclkRun & r_uclkGate`의 gate를 PCLK edge에서 올려서 짧은 pulse가 생겼다. RTL 시뮬레이션은 timing check가 없어 통과했고, GLS에서 UART_CLK flop 15개가 같은 edge에서 hold 위반으로 드러났다. 재시작도 `negedge r_uclkRun`에 맞춰 해결.

## 폴더

| 폴더 | 내용 |
|---|---|
| `1_rtl/` | V4 RTL (`v3_reuse/`: V3에서 그대로 쓰는 `uart_tx.v`, `uart_irq.v`) |
| `2_tb/` | TB, `rerun_apb.sh`, 시뮬레이션 결과 요약 |
| `2_tb/sv/` | SystemVerilog 랜덤 회귀 TB, 실행 · mutation 스크립트, 결과 |
| `3_syn/` | Genus 스크립트, SDC, 리포트, netlist 구조 검사, fmax sweep (`fmax_summary.txt`, `reports_fmax/`) |
| `4_pnr/` | Innovus 0~5 스크립트 (u80), 리포트, floorplan sweep, static IR (`ir/`) |
| `5_gls/` | GLS 스크립트, SDF 설정, 결과 요약 |
| `6_verify/lec/` | Conformal dofile과 console (RTL↔합성, 합성↔P&R) |
| `6_verify/sta_tempus/` | Tempus signoff STA 스크립트와 결과 |

PDK 경로와 라이브러리 이름은 일반 이름(`<PDK>/std`, `std_ss` 등)으로 바꿔 두었다. netlist, SDF, SPEF, DEF, GDS는 올리지 않는다.
