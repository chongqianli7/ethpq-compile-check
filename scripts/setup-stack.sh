#!/usr/bin/env bash
# Build the pinned ethPQ Lean stack (policy pins, FullLeanV7 recipe minus
# Docker/6-kernel/Rust guest-export). Public sources only; no credentials.
set -euo pipefail
STACK="${STACK:-$HOME/stack}"
mkdir -p "$STACK"
export PATH="$HOME/.elan/bin:$PATH"
if ! command -v lean >/dev/null; then
  curl -sSf https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh | sh -s -- -y --default-toolchain leanprover/lean4:v4.36.0
fi
lean --version
# Fast path: cache-restored olean trees are enough to compile bundles
# (compile-pr.py assembles LEAN_PATH itself; no lake build needed).
if [ -f "$STACK/full-lean/.lake/build/lib/lean/EthLib/Execution/Proofs/FrameTransactions.olean" ] \
   && [ -f "$STACK/extra-lean/lib/OptimalOTS/Riscv.olean" ] \
   && [ -f "$STACK/leanvm/formal/Statement/.lake/build/lib/lean/Statement/CostMachine.olean" ]; then
  echo "STACK_READY_CACHED"
  exit 0
fi

clone_pin() { # dir url commit
  if [ ! -d "$1/.git" ]; then
    mkdir -p "$1" && cd "$1" && git init -q && git remote add origin "$2"
  fi
  cd "$1"
  if [ "$(git rev-parse HEAD 2>/dev/null || true)" != "$3" ]; then
    git fetch -q --depth=1 origin "$3" && git checkout -q --detach FETCH_HEAD
  fi
  test "$(git rev-parse HEAD)" = "$3"
}

clone_pin "$STACK/leanvm" https://github.com/leanEthereum/leanVM.git b813e6792f81be77b6b6bef8baae539a0426fe48
clone_pin "$STACK/full-lean" https://github.com/ethereum/EthLib.git 7e6e4b9152463e04e21d1597bcfcd17cd3ca823c
cd "$STACK/full-lean"
sed -i 's/7784c66c30b7dd8e06423058190a7cb4f73511ef/b813e6792f81be77b6b6bef8baae539a0426fe48/g' lake-manifest.json lakefile.lean
mkdir -p .lake/packages
ln -sfn "$STACK/leanvm" .lake/packages/statement
ln -sfn "$STACK/leanvm" .lake/packages/lean-xmss-security
lake exe cache get
for sub in fast_fields Statement common lean_xmss lean_sphincs lean_da; do
  mkdir -p "$STACK/leanvm/formal/$sub/.lake/packages"
  for pkg in CompPoly VCVio PolyFun QuantumFoundations cslib mathlib batteries aesop Qq plausible proofwidgets importGraph LeanSearchClient Cli; do
    ln -sfn "$STACK/full-lean/.lake/packages/$pkg" "$STACK/leanvm/formal/$sub/.lake/packages/$pkg"
  done
done
export LAKE_NUM_THREADS="${LAKE_NUM_THREADS:-4}"
(cd "$STACK/leanvm/formal/fast_fields" && lake build FastFields)
(cd "$STACK/leanvm/formal/common" && lake build Common)
(cd "$STACK/leanvm/formal/lean_xmss" && lake build LeanXmss XmssSecurity)
(cd "$STACK/leanvm/formal/lean_sphincs" && lake build Sphincs FORS)
(cd "$STACK/leanvm/formal/lean_da" && lake build LeanDa PqDas)
# Statement without Rust guest-export Data: build the modules that do not need it.
(cd "$STACK/leanvm/formal/Statement" && lake build Statement.LeanIsa Statement.CostMachine Statement.Verifier.RingSwitch Statement.LeanDa Statement.HashSignatures Statement.Keccak || true)
lake build EthLib Proofs VCVio QuantumFoundations PolyFun CompPoly

# extra-lean: RiscvZkvm + OptimalOTS (recipe sed patches) + LeanVM params/semantics
clone_pin "$STACK/riscv-zkvm" https://github.com/Verified-zkEVM/riscv-zkvm.git b878729f3e58629819283635240d021b5f6c21ac
printf 'leanprover/lean4:v4.36.0\n' > "$STACK/riscv-zkvm/lean-toolchain"
(cd "$STACK/riscv-zkvm" && lake build RiscvZkvm.Rv64 RiscvZkvm.Rv64.Logic RiscvZkvm.Interpreter)
clone_pin "$STACK/ots-golf" https://github.com/leanEthereum/ots.golf-dev.git 8b140a99afa5b3e0bc785ab202c7b0a9c1f7fe7c
rm -rf /tmp/ots-formal && cp -a "$STACK/ots-golf/formal" /tmp/ots-formal
sed -i 's#import VCVio.EvalDist.BitVec#import VCVio.EvalDist.ProbabilityNotation#' /tmp/ots-formal/OptimalOTS/Model.lean
sed -i 's#Pr\[= true | \(.*\)\]#Pr{let b ← \1}[b = true]#' /tmp/ots-formal/OptimalOTS/Model.lean
sed -i 's/(given : G.Assignment)/(«given» : G.Assignment)/g; s/(given v)/(«given» v)/g' /tmp/ots-formal/OptimalOTS/Dag.lean
mkdir -p "$STACK/extra-lean/lib/OptimalOTS" "$STACK/extra-lean/lib/LeanVM/Facts" \
         "$STACK/extra-lean/lib/LeanVM/Parameters" "$STACK/extra-lean/lib/LeanVM/Semantics"
for item in "$STACK"/leanvm/formal/lean_sphincs/.lake/build/lib/lean/Sphincs* \
            "$STACK"/leanvm/formal/lean_sphincs/.lake/build/lib/lean/FORS* \
            "$STACK"/leanvm/formal/lean_da/.lake/build/lib/lean/LeanDa* \
            "$STACK"/leanvm/formal/lean_da/.lake/build/lib/lean/PqDas* \
            "$STACK"/riscv-zkvm/.lake/build/lib/lean/RiscvZkvm*; do
  [ -e "$item" ] && ln -sfn "$item" "$STACK/extra-lean/lib/$(basename "$item")"
done
cd "$STACK/full-lean"
lake env sh -eu -c '
  export LEAN_PATH="$LEAN_PATH:'"$STACK"'/extra-lean/lib"
  for mod in OptimalOTS/Model OptimalOTS/Dag OptimalOTS OptimalOTS/WholeWords \
             OptimalOTS/OracleAlgorithm OptimalOTS/RiscvMachine OptimalOTS/Riscv OptimalOTS/RiscvHint; do
    lean -R /tmp/ots-formal "/tmp/ots-formal/$mod.lean" \
      -o "'"$STACK"'/extra-lean/lib/$mod.olean" -i "'"$STACK"'/extra-lean/lib/$mod.ilean"
  done
  for mod in LeanVM/GetElemDecide LeanVM/KernelRfl LeanVM/Facts/IsaWith \
             LeanVM/Parameters/Field LeanVM/Parameters/MulN LeanVM/Parameters/PowN \
             LeanVM/Parameters/PohligHellman LeanVM/Parameters/Generator \
             LeanVM/Parameters/Isa LeanVM/Parameters/Whir \
             LeanVM/Semantics/Lemmas LeanVM/Semantics/KeccakCells; do
    lean -R "'"$STACK"'/leanvm/formal/lean_vm" "'"$STACK"'/leanvm/formal/lean_vm/$mod.lean" \
      -o "'"$STACK"'/extra-lean/lib/$mod.olean" -i "'"$STACK"'/extra-lean/lib/$mod.ilean"
  done
'
echo "STACK_READY"
