# ERR_CODE atomicity diagnostic

Test class: `tc_dma_err_code_atomicity_allch`  
Sequence: `dma_err_code_atomicity_allch_sequence`

This is an independent, serial diagnostic.  It does not modify TC07/TC08 or
the existing protocol, CSR, IRQ, reference-model, or scoreboard checkers.
It intentionally does not call `wait_for_dma_channel_terminal()`, because
that helper permits an ERR_CODE observation after the first ERR state.

| Scenario | Channel | Injected response | Source | Destination | Expected ERR_CODE |
|---|---:|---|---|---|---:|
| 1/2 | CH0 | RRESP/BRESP SLVERR | 0x00000000 | 0x00002000 | 1/2 |
| 3/4 | CH1 | RRESP/BRESP SLVERR | 0x00000400 | 0x00002400 | 1/2 |
| 5/6 | CH2 | RRESP/BRESP SLVERR | 0x00000800 | 0x00002800 | 1/2 |
| 7/8 | CH3 | RRESP/BRESP SLVERR | 0x00000c00 | 0x00002c00 | 1/2 |

Every transfer uses X_SIZE=64, Y_SIZE=1, BLEN=7 and legal aligned addresses.
Only one channel is active at a time.  R injection is channel-ID/beat-1;
B injection is bound to the AXI monitor's next global B handshake index.

Immediately after START, the test forks a passive AXI watcher and an
independent continuous APB CH_STATUS poller.  The watcher logs the first error
R handshake (`RID`, `RRESP`, beat, `RLAST`) or B handshake (`BID`, `BRESP`);
the poller never waits for that event and logs every raw status sample.  The first observed `BUSY=0 && ERR=1` must
already contain ERR_CODE 1 for read errors or 2 for write errors.  It logs that
raw status/time/error code and exactly three subsequent samples before W1C.
An early-code mismatch is reported as `RTL_OBSERVED` and
`FS_CONFIRMATION_REQUIRED`; it is evidence, not a claim of a confirmed RTL bug.
Finally, W1C clears CH_INT_STA and the sticky ERR state.

TC07/TC08 can miss this condition because `dma_expected_error_coverage_sequence`
first waits for ERR and then loops until `CH_STATUS[7:4] != 0`; that behavior is
preserved for those existing tests.

Compile only (completed; no simulation was run):

```sh
cd /home/jjt/axi/sim
make build DUMP_WAVE=0 tc=tc_dma_err_code_atomicity_allch
```

Future run command, deliberately not executed in this phase:

```sh
cd /home/jjt/axi/sim
make sim DUMP_WAVE=0 tc=tc_dma_err_code_atomicity_allch seed=1
```

Expected diagnostic logging includes:

```text
[ERR_CODE_ATOMICITY] CH1 R_ERROR time=... RID=1 RRESP=2 beat=1 RLAST=0
[ERR_CODE_ATOMICITY] CH1 FIRST_TERMINAL time=... status=0x00000014 err_code=1
[ERR_CODE_ATOMICITY] CH1 LATER_STATUS[0] time=... status=0x00000014 err_code=1
```

The potential failure signature is `FIRST_TERMINAL` status `0x00000004` for
read or `0x00000004` for write, followed by a later status with code 1 or 2.
All CH0--CH3 read and write cases are intentionally covered, so no channel is
preclassified as failing before simulation.

For Verdi, inspect `pclk`, APB `paddr/psel/penable/pwrite/prdata`, each
channel's `CH_STATUS`, AXI `AR*`, `RVALID/RREADY/RID/RRESP/RLAST`, and
`BVALID/BREADY/BID/BRESP`; correlate the watcher timestamps with the first
post-START APB status read.
