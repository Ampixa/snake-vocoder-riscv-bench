#!/usr/bin/env bash
# Benchmark a low-bit snake-activation neural vocoder on RISC-V.
# Measures realtime-factor (RTF) + perf cycles for 4-bit / 8-bit / fp16 weights.
# ~10 min, all public downloads. Run on any RISC-V Linux board (ideally RVV 1.0):
#   curl -sL https://raw.githubusercontent.com/Ampixa/snake-vocoder-riscv-bench/main/bench.sh | bash
# Set BENCH_FUNC_ONLY=1 for a build+run functional check (used by emulated CI).
set -e
WORK=${WORK:-$PWD/snake_bench}; mkdir -p "$WORK"; cd "$WORK"
HF=https://huggingface.co/remixerdec/Inflect-Nano-v1-GGUF/resolve/main
SR=24000
SUDO=$(command -v sudo || true)   # containers run as root (no sudo); boards have sudo

echo "== board =="
uname -srm; nproc 2>/dev/null || true
grep -m1 -iE "isa|model name|uarch" /proc/cpuinfo 2>/dev/null || true
echo

echo "== deps (cmake/gcc/git/curl) =="
MISS=""; for t in cmake git g++ make curl; do command -v "$t" >/dev/null || MISS="$MISS $t"; done
if [ -n "$MISS" ]; then echo "installing:$MISS"
  $SUDO apt-get update -qq && $SUDO apt-get install -y -qq cmake git build-essential curl ca-certificates || true
fi

echo "== fetch runtime (upstream) =="
[ -d InflectNanoTTS.cpp ] || git clone --depth 1 --recursive https://github.com/remixer-dec/InflectNanoTTS.cpp
( cd InflectNanoTTS.cpp && git submodule update --init --recursive 2>/dev/null || true )

echo "== build with RVV (rv64gcv; falls back to rv64gc) =="
FLAGS="-O3 -march=rv64gcv -mabi=lp64d"
cmake -S InflectNanoTTS.cpp -B build -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_C_FLAGS="$FLAGS" -DCMAKE_CXX_FLAGS="$FLAGS" >/tmp/cfg.log 2>&1 \
 || { echo "rv64gcv failed -> rv64gc (no vector)"; FLAGS="-O3 -march=rv64gc -mabi=lp64d";
      cmake -S InflectNanoTTS.cpp -B build -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_C_FLAGS="$FLAGS" -DCMAKE_CXX_FLAGS="$FLAGS" >/tmp/cfg.log 2>&1; }
cmake --build build -j"$(nproc 2>/dev/null || echo 2)" >/tmp/bld.log 2>&1 || { echo "BUILD FAILED"; tail -20 /tmp/bld.log; exit 1; }
BINp=$(find build -name inflect-nano -type f | head -1); echo "built: $BINp (flags: $FLAGS)"

echo "== fetch models (public, ~10 MB) =="
[ -f acoustic.gguf ] || curl -sL -o acoustic.gguf "$HF/acoustic/inflect_acoustic_f16.gguf"
[ -f cmudict.bin   ] || curl -sL -o cmudict.bin   "$HF/cmudict.bin"
for q in q4_0 q8_0 f16; do [ -f voc_$q.gguf ] || curl -sL -o voc_$q.gguf "$HF/vocoder/inflect_vocoder_$q.gguf"; done

TXT="The quick brown fox jumps over the lazy dog and runs away."

# --- functional-only mode (emulated CI): build + one run + verify, no timing ---
if [ -n "${BENCH_FUNC_ONLY:-}" ]; then
  "$BINp" -a acoustic.gguf -v voc_q4_0.gguf -d cmudict.bin -t "$TXT" -o p.wav >/dev/null 2>&1 || { echo "RUN FAILED"; exit 1; }
  b=$(stat -c %s p.wav 2>/dev/null || stat -f %z p.wav)
  [ "${b:-0}" -gt 44 ] && echo "FUNCTIONAL OK: 4-bit snake vocoder built + synthesized $(( (b-44)/2/SR ))s audio on $(uname -m)" || { echo "no audio produced"; exit 1; }
  exit 0
fi

# --- full benchmark (real board): RTF + perf cycles ---
HAVE_PERF=0; command -v perf >/dev/null 2>&1 && perf stat -e cycles true >/dev/null 2>&1 && HAVE_PERF=1
bench(){ local voc="voc_$1.gguf" N=5 t0 t1 cyc=""
  "$BINp" -a acoustic.gguf -v "$voc" -d cmudict.bin -t "$TXT" -o p.wav >/dev/null 2>&1 || { echo "  $1: RUN FAILED"; return; }
  local b; b=$(stat -c %s p.wav 2>/dev/null || stat -f %z p.wav); local a; a=$(awk "BEGIN{print ($b-44)/2/$SR}")
  t0=$(date +%s.%N); for i in $(seq 1 $N); do "$BINp" -a acoustic.gguf -v "$voc" -d cmudict.bin -t "$TXT" -o p.wav >/dev/null 2>&1; done; t1=$(date +%s.%N)
  if [ "$HAVE_PERF" = 1 ]; then cyc=$(perf stat -x, -e cycles "$BINp" -a acoustic.gguf -v "$voc" -d cmudict.bin -t "$TXT" -o p.wav 2>&1 | awk -F, '/cycles/{print $1;exit}'); [ -n "$cyc" ] && cyc=$(awk "BEGIN{printf \"  cyc/s-audio=%.3e\",$cyc/$a}"); fi
  awk "BEGIN{w=($t1-$t0)/$N; printf \"  %-5s audio=%.2fs wall=%.3fs RTF=%.2f %s\n\",\"$1\",$a,w,$a/w,($a/w>1?\"(REALTIME)\":\"(slower than realtime)\")}"
  [ -n "$cyc" ] && echo "       $cyc"
}
echo; echo "===== RESULTS (please copy-paste this whole block back) ====="
echo "board: $(uname -m), $(nproc) cores; flags: $FLAGS; perf=$HAVE_PERF"
grep -m1 -iE "model name|uarch|isa" /proc/cpuinfo 2>/dev/null || true
bench q4_0; bench q8_0; bench f16
echo "RTF>1 = faster than realtime."
echo "If you can read board power (USB meter/PMIC/PSU): avg watts during a run is GOLD — CI can't give energy."
echo "==========================================================="
