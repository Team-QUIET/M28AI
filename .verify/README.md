# M28AI Real-Code Verification Manifest & Schemas

This directory holds the monotonic verification floors and constructor-grounded LuaPlus 5.0.1 schema contracts for **M28AI** targeting **Supreme Commander: Forged Alliance (Steam `1.5.3599` / LuaPlus 5.0.1)** under **QUIET**.

All files in `.verify/` are pure JSON/schema/Markdown metadata (`0` `.lua` runtime files) checked by the external 4-pillar verification harness (`Frontline-Eyes/scfa/`).

## Layout

- [`manifest.json`](manifest.json) — Monotonic 0-burn verification floors (`max_lint_* == 0`, `min_census_functions_qed_pct == 100.0`, `max_census_* == 0`, Dual-SMT floors, LuaPlus diff-VM matches, 5 TLA+ protocol modules, and LuaPlus 5.0.1 bytecode limits).
- [`schemas.luai`](schemas.luai) — Constructor-grounded SCFA / LuaPlus 5.0.1 data schemas (`302` fields: `261` constructor-verified required + `41` explicitly nullable `?` optional/lazy keys, `41` module constants/globals, `43` function contracts, `22` SCFA engine method contracts, `6` non-nil guard predicates). Pure verification metadata; never loaded by SCFA.

## 4-Pillar Real-Code Verification Guarantees

| Pillar | Check | Status |
| :--- | :--- | :--- |
| **1. Static Lint & L2 Lua Safety** | 69 M28AI Lua files (`MAXUPVALUES <= 32`, `MAXLOCALS <= 190`, `MAXSTACK <= 245`, no `math.huge` / `%` / float `^`, `0` `continue`, `0` `OP_SETGLOBAL` leaks, 3/3 hook-chaining checks) + Dual-SMT (**Z3 == CVC5**) + 69-file schema-typed L2 census + git `diff-ratchet` + 100% `-- @intent` & 101 policy decision audit | **69/69 PASS (0 errors, 0 warnings); 63 fns / 515/515 Z3==CVC5 QED; 100.0% L2 QED (0 FAIL, 0 VAC)** |
| **2. Real Unit Suite & Steam RE / VM** | Full M28AI Lua behavioral unit suite (`unit-suite`) + live Steam `LuaPlus_1081.dll` differential VM (`luaplus-vm`) + Moho Engine C++ side-effects RE & oracle (`moho-re`) + headless Steam whitebox QA (`fast`) | **0 new M28AI failures; 233/233 Steam VM matches (0 mismatches); 11/11 whitebox PASS** |
| **3. TLA+ TLC Protocol Suite** | 5 formal M28AI TLA+ specs (`M28AsyncMonitors`, `M28CombatAndUnits`, `M28EconomyAndTeardown`, `M28IntelAndTransfer`, `M28Lifecycle`) with negative mutations and real-code TLC trace validation (`tla-suite`) | **5/5 TLA+ specs QED, 22/22 mutations caught, 10/10 trace checks PASS** |
| **4. Hypothesis Real-Lua Stateful Fuzzing** | Real `lupa.lua51` execution across 36 M28AI modules backed by RE-verified `moho_sim_oracle.lua` + TLC trace validation (`tla-fuzz`) | **0 Lua errors, 0 Moho oracle violations, live TLC trace QED** |
