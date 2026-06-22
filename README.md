# snake-vocoder-riscv-bench

Benchmark a **low-bit (4-bit weight) snake-activation neural vocoder** on RISC-V.

We're building toward **offline, sovereign Indic-language TTS on a cheap RISC-V part**.
The snake activation (`x + sin²(αx)/α`, as in BigVGAN/StyleTTS2 vocoders) has a `sin`
that stock RVV can't do natively — which makes RISC-V the interesting target. This repo
answers one question on **real silicon**: *does the quantized vocoder run realtime, and at
what cost?*

## Run it (~10 min, one paste)

On any RISC-V Linux board — ideally **RVV 1.0** (CanMV-K230, Banana Pi BPI-F3, Milk-V
Jupiter, Sipeed LicheePi 3A / MUSE Pi, or any SpacemiT K1 / Kendryte K230 / RVA23 part):

```bash
curl -sL https://raw.githubusercontent.com/Ampixa/snake-vocoder-riscv-bench/main/bench.sh | bash
```

It builds the upstream runtime with `-march=rv64gcv`, pulls ~10 MB of public GGUF models,
and prints a realtime-factor (RTF) table for 4-bit / 8-bit / fp16 weights, plus `perf`
cycles if available. **Just copy-paste the `RESULTS` block back to us** (it auto-includes
your board's ISA string).

🏆 **Most valuable:** if you can read board **power** during a run (USB-C meter / PMIC /
bench PSU) — even rough average watts — that's the number CI fundamentally can't produce.

## What's measured
- **RTF** (realtime factor): `audio_seconds / wall_seconds`. `>1` = faster than realtime.
- **cycles / second-of-audio** (via `perf`, if present).
- weights: 4-bit / 8-bit / fp16; same vocoder, public GGUFs.

## CI
- **Emulated (QEMU riscv64):** functional pre-flight on every push — proves the vocoder
  builds and synthesizes on RISC-V (no timing; emulated timing is meaningless).
- **Native RVV-1.0 (RISE runners):** real-silicon build + RTF, once enrolled with the
  [RISE project](https://riseproject.dev/)'s free RISC-V GitHub runners (e.g. BPI-F3 / K1).

## Credits / license
Builds on [`owensong/Inflect-Nano-v1`](https://huggingface.co/owensong/Inflect-Nano-v1)
(Apache-2.0) and the [`remixer-dec/InflectNanoTTS.cpp`](https://github.com/remixer-dec/InflectNanoTTS.cpp)
runtime; quantized GGUFs from [`remixerdec/Inflect-Nano-v1-GGUF`](https://huggingface.co/remixerdec/Inflect-Nano-v1-GGUF).
Apache-2.0. Contributors who run the benchmark are credited in the open release.
