# M28AI Formal Verification & Quantitative QA Specs

This directory holds the machine-checkable formal specification contracts, Signal Temporal Logic (STL) quantitative runtime baselines, and monotonic verification floors for **M28AI** targeting **Supreme Commander: Forged Alliance (Steam `1.5.3599` / LuaPlus 5.0.1)** under **QUIET**.

All files in `.verify/` are pure JSON/Markdown metadata (no `.lua` runtime files) and are checked byte-for-byte against the external verification harness (`Frontline-Eyes/scfa/` + `prove/lean/ScfaProve/`).

## Layout

- [`manifest.json`](manifest.json) — Monotonic verification floors (Lean 4 theorem/module counts, 0 `sorry`/custom `axiom`, 0 lint errors/warnings, LuaPlus 5.0.1 bytecode limits, dual-SMT, L2 census & diff-VM floors, and extracted Lua sources).
- [`schemas.luai`](schemas.luai) — Constructor-grounded SCFA / LuaPlus 5.0.1 data schemas (`302` fields: `261` constructor-verified required + `41` explicitly nullable `?` optional/lazy keys, `41` module constants/globals, `43` function contracts, `22` SCFA engine method contracts, `6` non-nil guard predicates). Pure verification metadata; never loaded by SCFA.
- [`stl_baselines.json`](stl_baselines.json) — Quantitative `SCFA-STL-01..14` (and `04b`) robustness thresholds for sim speed, tick stutters, GC churn, late-game heap per unit, dead-entity retention, factory selector latency, mass-overflow continuity, live `Projectile.lua` hook dispatch, spatial non-stagnation, enemy pathability initialization liveness, and zero nil/NaN telemetry faults.
- [`specs/`](specs/) — Machine-checkable invariant specs compiled to Lean 4.14.0 (`SpecSuiteProofs.lean`), Lua guards, Python spec tests, and STL rules:
  - [`eco_factory_gate.spec.json`](specs/eco_factory_gate.spec.json) — Factory eco-stall bypass, overflow continuity, and T1-to-T3 mex tier gate invariants.
  - [`hook_chain_commutativity.spec.json`](specs/hook_chain_commutativity.spec.json) — Non-destructive hook chaining (`Projectile.lua` with QCE, `ScenarioUtilities.lua` preserving non-M28 brains, `orders.lua` `GetOrderBitmapNames`).
  - [`micro_sentinel_bounds.spec.json`](specs/micro_sentinel_bounds.spec.json) — LuaPlus 5.0.1 finite sentinel (`1e9` replacing nil `math.huge`), `^` bitwise-XOR guard, bounded queues/tables, safe division (`SafePositiveRatio`), single destroyed-building monitor, own-brain Ctrl-K isolation, and `GiveEngi` loop termination.
  - [`spatial_grid_soundness.spec.json`](specs/spatial_grid_soundness.spec.json) — 64-unit land/naval threat spatial grid coverage (`max_building_size = 26`), distance monotonicity, tick-0 enemy pathability refresh guard (`ShouldRefreshEnemyPathability`), and WZ plateau/LZ nested schema.

## Verified Guarantees (`V307`)

| Layer | Check | Status |
| :--- | :--- | :--- |
| **Static & Bytecode Lint** | 69 M28AI Lua files incl. 4 live `lua/AI/guards/` modules (`MAXUPVALUES <= 32`, `MAXLOCALS <= 190`, `MAXSTACK <= 245`, no `math.huge` / `%` / float `^`, `0` `continue`, `0` `OP_SETGLOBAL` leaks, 3/3 hook-chaining checks) | **69/69 PASS (0 errors, 0 warnings)** |
| **Dual-SMT Proof Kernel** | Curated M28AI safety obligations cross-checked with **Z3 5.5.0 == CVC5 1.5.0** + 69-file schema-typed L2 census + git diff-ratchet | **63 fns / 515/515 Z3==CVC5 QED; 2,339/2,339 fns (100.0%) L2 QED (0 FAIL, 0 VAC)** |
| **Lean 4.14.0 Proofs** | 9 zero-import `ScfaProve` modules (incl. `ExtractedL3` synced to 13 live M28AI Lua sources & live `lua/AI/guards/` runtime bridge) | **211 public theorems, 0 `sorry`, 0 `axiom`** |
| **Behavioral Audit & Contracts** | Pure-comment `-- @intent` docs, formal `@verify L2` / `@requires` / `@ensures` contracts, real-Lua locked policy decision suite, and Moho oracle + TLA+ TLC + Hypothesis stateful fuzzing (32 modules) | **2,339/2,339 fns (100.0%) documented, 1,448 contracted, 101/101 policy decisions PASS, 0 Moho oracle violations** |
| **Steam LuaPlus 5.0.1 VM** | Differential VM model verified directly against live Steam `SupremeCommander.exe` + `LuaPlus_1081.dll` + `MohoEngine.dll` | **233/233 matches (0 mismatches)** |
| **Behavioral Unit Suite** | M28AI Lua behavioral & regression tests | **0 new M28AI failures across full suite** |
| **Live Steam QA & STL** | Native 600s 2v2 whitebox QA (`--3d`) + multi-map/multi-faction 3-seed Steam falsifier (`Le_Jintero`, `SCMP_007`, `Ocean_Scamps_V2`) + quantitative `SCFA-STL-01..14` | **11/11 whitebox PASS, 9/9 STL PASS, 3/3 falsifier PASS, 0 Lua errors, 0 loc warnings** |
