# UART V3 on Arm Cortex-M0 (CMSDK) — SoC 통합 · 펌웨어 검증

직접 설계한 UART V3 APB IP를 Arm Cortex-M0 DesignStart 기반 `cmsdk_mcu` 시스템에 붙이고,
C 펌웨어로 레지스터 설정부터 인터럽트 기반 송수신까지 RTL 시뮬레이션으로 검증했다.

| 단계 | 내용 | 결과 |
|---|---|---|
| G1 | CMSDK APB 규격 wrapper 단독 검증 (slot decode · PSLVERR · 레지스터 R/W · RX read wait) | ALL PASS (`g1/`) |
| G2 | Cortex-M0 + AHB→APB bridge + 확장 슬롯 12에 V3 연결, C 펌웨어 (IRQ 기반 loopback) | **ALL PASS** (`g2/g2_result.log`) |
| G2F | 같은 시스템에서 V3 PSLVERR → bridge AHB ERROR → Cortex-M0 HardFault, 오류 3종 · 정확한 fault PC · 복귀 후 정상 동작 | **ALL PASS** (`g2f/g2f_result.log`) |

> Arm DesignStart RTL(`cortexm0ds_logic.v`, `cmsdk_*`)과 수업 테스트벤치는 라이선스 때문에 포함하지 않는다.
> 이 폴더에는 직접 작성한 파일(wrapper, 연결 include, 펌웨어, 스크립트)과 원본에 대한 수정 내용만 있다.

## 구조

```mermaid
flowchart LR
  ROM[AHB ROM<br/>hello.hex] --> CM0[Cortex-M0]
  CM0 --> AHB[AHB bus]
  AHB --> SRAM[AHB SRAM]
  AHB --> BR[AHB → APB bridge]
  BR --> U2[CMSDK UART2<br/>0x4000_6000<br/>console]
  BR --> W[cmsdk_uart_v3_wrapper<br/>ext slot 12<br/>0x4000_C000]
  W --> V3[uart_apb<br/>UART V3]
  V3 -- o_irq --> NVIC[NVIC IRQ16]
  NVIC --> CM0
  U2 -- P1[5] --> CAP[tb uart capture<br/>log]
```

| 항목 | 값 |
|---|---|
| CPU | Arm Cortex-M0 DesignStart (`cmsdk_mcu`, 수업 실습 시스템) |
| 버스 | AHB-Lite → `cmsdk_ahb_to_apb` → `cmsdk_apb_subsystem` 확장 포트 12 |
| 주소 | 0x4000_C000 – 0x4000_CFFF (V3 레지스터 0x00 – 0x1C) |
| 인터럽트 | V3 `o_irq` → `intisr_cm0[16]` (NVIC IRQ 16) |
| 클럭 | V3 `clk` = `PCLK` (게이트 안 된 클럭, baud 카운터가 멈추지 않도록) |
| RTL | UART V3 5 ns 최종본 (`1_rtl_ro` 계열, `STRICT_APB_ERR = 1`) |
| 시뮬레이터 | Xcelium 22.03, function sim (`+define+function_sim`) |
| 펌웨어 | C, `arm-none-eabi-gcc 13.2 -mcpu=cortex-m0 -Os`, 1,352 B |

## 원본 시스템에 대한 수정 (복사본에만 적용, `g2/setup_g2.sh`)

| 파일 | 수정 |
|---|---|
| `cmsdk_mcu_system.v` | `APB_EXT_PORT12_ENABLE` 0 → 1 |
| | `ext12_psel / prdata / pready / pslverr` 를 V3 wrapper에 연결 |
| | `intisr_cm0[31:16]` 에 `{v3_zero15, v3_irq}` OR → IRQ 16 |
| | `` `include "g2_v3_inst.vh" `` (wire 선언 + wrapper 인스턴스) |
| `tb_cmsdk_mcu.v` (→ `tb_g2.v`) | 종료 시간 32.7 µs → 3 ms, `$shm` 덤프 추가 |

wrapper는 G1 그대로 사용했다. G1 wrapper는 `PADDR[15:12] == 4`를 자기 슬롯으로 보므로,
확장 포트에서는 `{4'h4, PADDR[11:0]}`를 넣어 G1 계약을 바꾸지 않고 재사용했다.

## 펌웨어 시나리오 (`g2/v3_test.c`)

1. 콘솔 : CMSDK UART2 초기화 (`hello.hex`를 역어셈블해 같은 설정 사용 : BAUDDIV 16, CTRL 0x41, P1[5] alt function)
2. SRAM byte write 확인 (아래 디버깅 참고)
3. V3 레지스터 : `BAUDDIV = 1` (1 bit = 32 PCLK), `CTRL = 0x87` (enable · TX · RX · loopback) 쓰고 다시 읽기
4. `IRQ_EN = RX not empty`, NVIC IRQ 16 enable, `cpsie i`
5. `TXDATA` 에 A5 · 5A · 3C 연속 쓰기 → 내부 loopback → ISR가 RX FIFO를 비우며 저장
6. 수신 값 · 개수, ISR 진입, `FIFO_LEVEL = 0`, `STATUS` idle 확인 → `PASS:` / `FAIL:` 를 UART2로 출력
7. `0x04` 전송 → tb uart capture가 시뮬레이션 종료

## 결과

```
9899 ns UART: G2: Cortex-M0 + UART V3 (APB slot 12)
32369 ns UART: PASS: BAUDDIV = 0x00000001
38655 ns UART: PASS: CTRL = 0x00000087
63442 ns UART: PASS: RX count = 0x00000003
69868 ns UART: PASS: RX[0] = 0x000000A5
76294 ns UART: PASS: RX[1] = 0x0000005A
82720 ns UART: PASS: RX[2] = 0x0000003C
91624 ns UART: PASS: ISR entered (>0) = 0x00000001
115011 ns UART: ** V3 UART G2 ALL PASS **
```

전체 로그 : [`g2/g2_result.log`](g2/g2_result.log)

## 버스 오류 경로 : PSLVERR → HardFault (`g2f/v3_fault.c`)

G2와 같은 시스템 · 같은 V3 RTL(`STRICT_APB_ERR = 1`)에서 펌웨어만 바꿨다 (실행 폴더 `SIM/G2F`, G2 파일 복사).

```
V3 o_pslverr ─► cmsdk_ahb_to_apb : HRESP = ERROR (2 cycle) ─► Cortex-M0 : BusFault 없음 → HardFault
```

| 케이스 | V3가 PSLVERR를 내는 이유 | 확인 |
|---|---|---|
| 0x4000_C020 읽기 | 슬롯 안이지만 레지스터 없는 offset | HardFault +1, stacked PC = `fault_ld` (0x1DA) |
| RXDATA 쓰기 | 읽기 전용 레지스터 | HardFault +1, stacked PC = `fault_st` (0x1E4) |
| RX FIFO가 빈 상태에서 RXDATA 읽기 | 읽을 데이터 없음 | HardFault +1, stacked PC = `fault_ld` |
| 정상 접근 (BAUDDIV · CTRL) | — | HardFault 0 |
| 오류 3회 이후 | — | BAUDDIV · CTRL 값 유지, FIFO 0, loopback 1 byte(C3) 정상, HardFault 총 3 |

HardFault 핸들러는 EXC_RETURN bit 2로 MSP/PSP를 고르고, 스택 프레임의 PC(`sf[6]`)를 기록한 뒤 2 byte(16-bit LDR/STR)를 더해 복귀한다.
오류를 낼 명령은 inline asm 라벨(`fault_ld`, `fault_st`)로 고정하고 low register만 써서 16-bit 인코딩을 보장했다 (역어셈블로 확인).
그래서 "HardFault가 났다"가 아니라 **"그 load/store 명령에서 났다"** 를 비교한다.

```
44983 ns UART: CASE: read  0x4000C020 (unmapped)
54664 ns UART: PASS:   HardFault count +1 = 0x00000001
66410 ns UART: PASS:   stacked PC = faulting instr = 0x000001DA
74404 ns UART: CASE: write RXDATA (read-only)
95831 ns UART: PASS:   stacked PC = faulting instr = 0x000001E4
113863 ns UART: CASE: read  RXDATA while empty
135290 ns UART: PASS:   stacked PC = faulting instr = 0x000001DA
178088 ns UART: PASS: loopback byte after faults = 0x000000C3
194251 ns UART: ** V3 UART G2F ALL PASS **
```

전체 로그 : [`g2f/g2f_result.log`](g2f/g2f_result.log). 같은 오류 경로를 RV32I MCU에서는 store access fault(mcause 7)로 확인했다 (RV32I_MCU 레포 `t12_pslverr`).

## 파형 (SimVision, `g2.shm`)

V3 wrapper 포트 기준. `PADDR/PWDATA/PENABLE`은 모든 APB 슬레이브가 공유하는 버스라 콘솔 UART2 트래픽도 보이며, V3 접근은 `PSEL=1` 구간만 해당한다.
(wrapper 입력 `PADDR`은 `{4'h4, PADDR[11:0]}`이므로 V3 레지스터가 `40xx`로 표시된다.)

**전체 흐름 (48 – 56.5 µs)** : TXDATA 3회 쓰기 → loopback 1 frame 후 IRQ↑ → ISR가 STATUS 확인 · RXDATA pop → IRQ↓, byte마다 반복

![overview](img/g2_wave_overview.png)

**TXDATA 쓰기 (48.80 – 48.92 µs)** : A5 · 5A · 3C, 쓰기는 SETUP + ACCESS (wait 0)

![tx](img/g2_wave_tx.png)

**IRQ → ISR 진입 (50.9 – 51.4 µs)** : IRQ↑ 후 약 245 ns에 ISR의 첫 APB 접근

![isr](img/g2_wave_isr.png)

**RXDATA 읽기 (51.36 – 51.40 µs)** : 읽기 1 wait state, `PREADY=1`인 클럭에 `PRDATA = 0xA5` 샘플 후 IRQ↓.
wait 구간의 `PRDATA`(0x30)는 CPU가 샘플하지 않는 값이다.

![rx](img/g2_wave_rx.png)

> 시간 값은 캡처 화면 눈금에서 읽은 값 (±5 ns).
> 덤프는 `$shm_probe(tb_cmsdk_mcu, "AC")` 사용 — `"AS"`는 cell로 컴파일된 `cmsdk_mcu` 아래를 기록하지 않았다.

## 디버깅 : 수신 3바이트가 모두 마지막 값(0x3C)으로 읽힘

| 단계 | 확인 | 결론 |
|---|---|---|
| 증상 | 첫 실행에서 RX[0..2] = 3C · 3C · 3C, 개수(3) · ISR · FIFO 상태는 정상 | 데이터만 틀림 |
| 1 | `+define+G2_DBG` 로 V3 APB 트랜잭션 · TX push · RX pop 출력 ([`g2_dbg.vh`](g2/g2_dbg.vh)) | push 순서 a5 → 5a → 3c 정상, pop 3회가 byte 간격(약 2.3 µs)으로 발생 → **UART V3 정상** |
| 2 | 3C는 마지막(39,869 ns)에 pop 됐는데 RX[0]도 3C | 저장된 값이 나중에 덮어써짐 → 메모리 쪽 |
| 3 | 펌웨어에서 SRAM에 0x11 · 22 · 33 · 44를 byte store 후 word로 읽기 | **0x44444444** |
| 원인 | Cortex-M0는 byte store 시 HWDATA 4 lane에 같은 byte를 싣는다. 수업 TB SRAM 모델이 HSIZE(byte enable)를 무시하고 4 lane을 모두 써서 마지막 byte가 word 전체를 덮음 | TB 메모리 모델 한계 |
| 조치 | 수신 버퍼를 `uint32_t` 배열로 변경 (UART V3 RTL 수정 없음) | ALL PASS |

로그 : [`g2/g2_debug_byte_lane.log`](g2/g2_debug_byte_lane.log)

## 한계

- 수업 TB SRAM 모델은 byte/halfword write를 지원하지 않는다. 펌웨어는 word 접근만 쓰도록 맞췄고, 모델 자체는 고치지 않았다.
- function sim(RTL)만 수행. CMSDK 시스템 + V3의 합성 · P&R · GLS는 하지 않았다.
- 오류 응답(PSLVERR) 경로는 G2F에서 HardFault까지 확인했다. PSLVERR 조건 중 TX FIFO full 상태의 TXDATA 쓰기는 G2F에 넣지 않았고 G1 단독 검증 결과로 대신한다.
- V3 외부 RX 핀은 사용하지 않고 내부 loopback만 확인했다.

## 실행

```
# 펌웨어 (arm-none-eabi-gcc 가 있는 PC)
cd g2 ; sh build_fw.sh            # -> hello.hex

# 서버 (Arm DesignStart · 수업 시스템이 ~/cm0_g2/SoC 에 있다고 가정)
sh setup_g2.sh                    # 복사본 패치 + 실행 폴더 구성
cd ~/cm0_g2/SoC/SoC_make_G45/TOP/SIM/G2
sh run_g2.tcl                     # +define+G2_DBG 추가 시 APB trace 출력

# G2F (버스 오류 → HardFault) : 펌웨어만 다름
cd g2f ; sh build_fault.sh        # -> hello.hex (PC)
mkdir -p ~/cm0_g2/SoC/SoC_make_G45/TOP/SIM/G2F    # 서버 : G2 실행 파일 복사 후 hello.hex 교체
cd ~/cm0_g2/SoC/SoC_make_G45/TOP/SIM ; cp G2/tb_g2.v G2/run_g2.tcl G2/g2_v3_inst.vh G2/g2_dbg.vh G2F/
cd G2F ; sh run_g2.tcl
```
