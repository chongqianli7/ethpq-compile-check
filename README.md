# ethpq-compile-check

Parallel compile offload for already-open ethPQ PR bundles.

- Trigger: `workflow_dispatch` with a JSON list of `{"repo","pr"}` items;
  each item compiles in parallel (matrix) against the pinned Lean 4.36
  stack (EthLib/leanVM/VCVio/QuantumFoundations/PolyFun/CompPoly/
  OptimalOTS/RiscvZkvm, policy pins), with `actions/cache` on the stack.
- Input is only the public artifact bundle of an already-open PR.
- No secrets are referenced. The workflow token is read-only
  (`permissions: contents: read`) and only checks out this repo.
  No wallet or portal credentials ever enter Actions.
- Verdict: PASS only if the source compiles and `#print axioms` stays
  within propext / Classical.choice / Quot.sound (no sorryAx).
