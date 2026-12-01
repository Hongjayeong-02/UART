# Signoff STA (Tempus) · UART V4 (floorplan u80)

[`sta_tempus_v4.tcl`](sta_tempus_v4.tcl) : UART V3 · RV32I MCU 칩과 같은 흐름. P&R DB는 읽기만 했다.

1. BEST SPEF 추가 생성. P&R flow는 WORST만 쓴다.
2. `read_design` → `read_spef` WORST · BEST
3. `set_propagated_clock` → `update_timing -full`
4. 점검 3종 : check_timing · 주석률 · coverage
5. setup / hold · 도메인별 · CDC 리포트

| 항목 | Innovus (`timeDesign`) | Tempus (SI on) |
|---|---|---|
| Setup WNS (FUNC_SS_WORST) | +3.689 ns | **+3.693 ns** |
| Hold WNS (FUNC_FF_BEST) | +0.006 ns | **+0.006 ns** |
| PCLK setup / hold | — | +3.693 / +0.006 ns |
| UART_CLK setup / hold | — | +17.630 / +0.018 ns |
| CDC PCLK → UART_CLK (`set_max_delay` 10 ns) | +8.738 ns | **+8.739 ns** |
| CDC UART_CLK → PCLK | +8.525 ns | **+8.525 ns** |
| Violated (setup · hold · recovery · removal · pulse width · external delay) | — | **0** |
| SPEF 주석 (real net) | — | 100 % (1,774 / 1,774) |

**Untested.** 모두 SDC 의도 또는 상수 출력이다.

| Check | 개수 | 이유 |
|---|---|---|
| PulseWidth | 305 | 비동기 reset 핀 (Recovery 검사 대상 305개와 같은 수, clock 없는 endpoint) |
| ExternalDelay early · late | 16 · 16 | `o_prdata[31:16]` 상수 0 (LEC Unreachable 16과 같은 비트) |
| Hold false path | 53 | CDC hold (`set_false_path -hold` PCLK ↔ UART_CLK). config req/ack 동기화기 1단 포함 |
| Setup · Hold const | 2 · 2 | reset synchronizer 1단 D = 1 (`u_prst` · `u_urst`) |
| Recovery · Removal false path | 4 · 4 | reset synchronizer 2개 × 2단 RN : 비동기 assert (`set_false_path -from` reset 포트) |

Setup untested가 2개뿐이다. CDC 1단 flop은 false path가 아니라 `set_max_delay`로 setup 쪽이 검사되기 때문이다 (`cdc_spec.md`의 SDC 방침과 같음).
