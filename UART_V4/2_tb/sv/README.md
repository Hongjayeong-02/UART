# UART V4 — SystemVerilog 랜덤 회귀 TB

기존 TB(`2_tb/*.v`)는 시나리오를 정해 둔 directed test다. 이 TB는 설정과 동작을 매 반복 무작위로 뽑아, 정해 둔 시나리오 밖의 조합을 scoreboard로 검사한다.

## 구성

| 부분 | 내용 |
|---|---|
| 랜덤 설정 | BAUDDIV 1~3, parity none/even/odd, stop 1/2, data 7/8 → 프레임 형식 12종 |
| 랜덤 동작 | TX 0~20 byte (5번에 1번은 FIFO full까지 연속 쓰기), RX 0~12 frame (정상 70 / parity 오류 15 / frame 오류 15 %), RX overflow 20 %, CFG_BUSY 중 설정 쓰기 40 % |
| TX 검사 | `o_uartTx` 라인 모니터가 같은 설정으로 프레임을 해석 → start · data · parity · stop bit와 byte 순서를 기대 FIFO와 비교 |
| RX 검사 | BFM이 `i_uartRx`로 프레임 전송 (오류 주입 포함) → RXDATA `{frameErr, parityErr, data}`, IRQ_STATUS sticky, W1C clear 비교. overflow는 18개 전송 후 앞 16개만 남는지 확인 |
| 설정 거절 | CFG_BUSY 중 CTRL · BAUDDIV 쓰기 → PSLVERR, 값이 바뀌지 않았는지 다시 읽어 확인 |
| 프로토콜 규칙 7개 | PREADY는 ACCESS에서만, PSLVERR는 PREADY와 함께, read data X 없음, read 1 wait, IRQ = enable된 status OR, 출력 X 없음, PSLVERR는 CTRL/BAUDDIV 쓰기에서만 |
| 기능 커버리지 | 프레임 형식(TX · RX) · BAUDDIV · RX 오류 × parity × data 폭 · RX data 구간 · APB 레지스터 × 방향 · 설정 거절 · 코너(TX full, RX overflow, RX full, IRQ) |

PCLK 10 ns, UART_CLK 20.833 ns (비동기). APB는 PCLK falling edge에서 구동해 DUT 샘플링과 경쟁이 없다.

## 실습 서버 라이선스 제약과 대응

서버 Xcelium은 SV RTL · 간단한 SVA는 실행되지만, **class나 queue가 들어간 snapshot은 실행 단계에서 `NOLICN`** 으로 멈춘다 (한 줄짜리 예제 3개로 구분 확인). 그래서 이 TB는

- 랜덤 항목을 class + `randomize()` 대신 **packed struct + `$urandom_range`** 로 만든다 (원래 제약과 같은 비율).
- queue 대신 **고정 배열 ring buffer**를 쓴다.
- 이 TB의 concurrent SVA도 같은 이유로 실행되지 않아, 기본 모드(`lab`)에서는 **같은 7개 규칙을 PCLK 절차형 체크**로 검사한다. SVA 원문은 `NO_SVA`를 빼면 그대로 쓰인다.
- covergroup도 `NO_COVER`로 끄고, 같은 bin을 **카운터 배열(FCOV)** 로 센다. 서버에 imc가 없어 merge는 시드 합집합 hole 계산으로 대신한다.

## 결과 (Xcelium, 시드 8 × 40 iteration) — [`sim_results_sv.txt`](sim_results_sv.txt)

| 항목 | 결과 |
|---|---|
| 시드 | **8 / 8 ALL PASS**, errors 0 |
| TB 구분력 | 버그 주입 3종 모두 FAIL (아래 mutation) |
| 검사 수 | scoreboard checks 978,471, TX frame 3,508 |
| 기능 커버리지 | 8개 항목 모두 시드 합집합 100 % (시드 하나만으로는 RX 오류 15~16/16, TX 형식 10~12/12) |
| 프로토콜 규칙 | 7개 규칙, 위반 0 |

## TB 구분력 (mutation)

RTL 복사본에 버그를 하나씩 넣어 TB가 FAIL하는지 본다 (`mut_sv.sh`, 원본 RTL은 건드리지 않음). Xcelium, seed 1, 10 iteration :

| 버그 | 결과 | 처음 검출된 내용 |
|---|---|---|
| M1 `uart_tx` parity 누적에서 data bit0 누락 | **FAIL** (28 errors) | TX parity bit 불일치 |
| M2 `uart_irq` overflow sticky W1C clear 막힘 | **FAIL** (8 errors) | W1C 후 sticky 남음 |
| M3 `uart_irq` frame error sticky set 막힘 | **FAIL** (5 errors) | IRQ_STATUS frame sticky 0 (기대 1) |

세 버그 모두 원본 RTL에서는 PASS인 같은 TB가 잡는다 → 위 PASS가 "검사를 안 해서 통과"가 아님을 확인.

## TB를 만들며 고친 문제

- **static 블록 안의 선언 초기화** : `initial` · `always` 같은 static 블록에서 `bit [7:0] e = pop();` 은 시뮬레이션 시작 때 한 번만 초기화된다. Xcelium이 `*W,VARIST`로 경고 → 선언과 대입을 분리.
- **선언 전 사용** : 커버리지 배열을 TX 모니터보다 뒤에 선언 → Xcelium `*E,UNDIDN`. 로컬 시뮬레이터는 통과시켰으므로, 이후 slang 파서로 세 모드(`lab` / `nocov` / `full`)를 먼저 검사.
- **APB 구동 경쟁** : TB가 PCLK rising edge에서 신호를 바꾸면 시뮬레이터마다 DUT 샘플링 순서가 달라진다 → falling edge 구동으로 통일.

## 실행

```
cd ~/UART_V4
bash tb/sv/run_sv.sh                 # 시드 1~8, 40 iteration, mode lab
bash tb/sv/run_sv.sh "1 2 3" 10 lab  # 시드 · 반복 수 · 모드 지정 (lab | nocov | full)
bash tb/sv/mut_sv.sh                 # mutation 3개 : 모두 FAIL 이어야 함
```

서버 경로 `rtl/`, `rtl_v3/`, `tb/sv/`는 레포의 `1_rtl/`, `1_rtl/v3_reuse/`, `2_tb/sv/`에 해당한다.
