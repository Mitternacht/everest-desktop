# Liquid glass measurements, 2026-12-04

Raw output behind the numbers in [LIQUID-GLASS-RESEARCH.md](../../LIQUID-GLASS-RESEARCH.md). Intel Iris Xe (ADL GT2), 2560x1440.

- `bench-iris-xe-levels3.txt`, `bench-iris-xe-levels4.txt`: `glassbench` medians, GPU at 1300-1350 MHz (`gpu-clock-bench.txt`, MHz samples every 0.25 s; 0 means idle).
- `nested-*.log`: `EVEREST_GLASS_TIMING` summaries from `nested-load-run.sh` (nested preview at 60 Hz, a scrolling terminal behind the glass). Per-frame GPU time is gpu-ms/s divided by 60. The `call damage` lines describe the first calls. Files without `with-notifications` had the empty notifications layer's blur switched off (`NOTIF_NOBLUR=1`). `gpu-clock-nested.txt` holds the GPU clock during a liquid run.
