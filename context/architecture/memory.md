# Memory Flow

> **Status:** target design, pending operator approval. Phase B is on `main` (#1144): `src/services/memory/` with today's numbers; the model surfaces (load warning, badges, memory figure, increase-context sheet and chat button, Pal offer) decide through it; dictation, voice entry and voice automation's forced bands do too (pending #1147). Android and iOS probe evidence is in (S23, Pixel 9, OnePlus 6, iPhone 13 Pro). Not yet measured: the iOS tripwire.

## Purpose

How the app decides whether something fits in memory:
- the **need** of everything resident together;
- the **capacity** this phone gives the app, measured by writing memory rather than read from the OS;
- the one **policy** that turns the two into fits / check / tight / won't fit;
- the **safety net** that turns a kill during a load into a clean failure.

Out of scope: loading itself (`model-loading.md`), the Whisper and TTS engines (`asr.md`, `tts.md`), voice-mode entry UI (`voice-mode.md`), disk-space preflights, and speed gates (the voice and dictation device-tier gates decide latency, not memory).

## Code map

| Path | Role |
| --- | --- |
| `src/services/memory/check.ts` | `check(set, op, total)` (sync, never throws; an estimator throw or an unread total where the operation needs one is `{kind: 'unavailable'}`) and `checkNow(set, op)` (reads total RAM, never rejects). Both take `{acceptedNeedBytes}` for dictation's accepted need (pending #1147). Target (pending POC-274): `check(set) → {status, needBytes, capacityBytes, totalBytes, rows, killedBefore}` with no operation; `confirm(set)` runs the probe for a `check` status and returns `fits` or `tight` with `reachedBytes` |
| `src/services/memory/budget.ts`, `policy.ts` | the phase C seam, and the only place a fit line, share, fallback or zone lives. `budgetFor(op, total)` is today's per-operation table (`load`, `badge`, `context`; `speech` (pending #1147): Android `ASR_ANDROID_RAM_SHARE` × total RAM, iOS `ASR_IOS_CEILING_SHARE` × `availableMemoryCeiling`), read at call time; `classify` is the one zone rule, plus (pending #1147) `fitBytes: null` (no fit line) → `fits` and a tight need ≤ `acceptedNeedBytes` → `fits` (never a `wont_fit`). `readTotalMemory()` never rejects |
| `src/services/memory/need.ts` | `need(set)` → chat row (one `getModelMemoryRequirement` call for model + projector + draft, or the resident context's `loadedModelBytes`), stt row (`ASR_TIERS[tier].runtimeBytes`) (pending #1147), tts row (`TTS_ENGINE_RUNTIME_BYTES`, none for `system`); rows in that order. Target (pending POC-274): a row per component with its `basis` (`engine` / `gguf` / `size`) |
| `src/services/memory/ggufNeed.ts` (pending POC-274; replaces `utils/memoryEstimator.ts`) | per-architecture formula from GGUF metadata: weights, per-layer KV, recurrent state, compute, checkpoints, draft, MTP, projector |
| `src/utils/memoryEstimator.ts` | the `gguf` basis until `ggufNeed.ts` takes it over: `parseGGUFMetadata`, `tiedEmbeddingBytes` and the per-architecture text-side formula. The projector stays at file size × 1.1. Fixtures: `jest/fixtures/gguf-memory/` (captured metadata, llama.cpp buffer sizes, full-fill written compute, embedding tensor descriptors) |
| `src/services/memory/capacity.ts` (pending POC-274; replaces the stored ceiling) | `capacity()`: the lowest recent pressure-stopped probe, else the platform prior, capped by kills |
| `src/services/memory/residentSet.ts` | `residentNow()` = chat slot (`loadedModelBytes`, 0 when none) + the active TTS engine; `withAdded(set, slots)` replaces slots; `proposeChat(model, {projector, nCtx, draft})` builds a chat about to load; `pairedDraft(model)`; `withTtsSwap(set, engine)` (pending #1147) fills the tts slot with the larger of the resident and the chosen engine (a tie keeps the chosen). Target (pending POC-274): also the pinned Whisper tier |
| `src/services/memory/deps.ts` | `memoryDeps(model?)`, a fixed-length list of the values the budget and the resident set read; observers spread it into their memo or effect deps |
| `src/store/MemoryStore.ts` (pending POC-274) | probe log, outcome log (kills), marker, `ready` (hydrated and last session classified). Single writer of all of them |
| `src/specs/NativeHardwareInfo.ts`, `HardwareInfoModule.{kt,mm}`, `hardware_info.cpp` | additions (pending POC-274): `probeMemory(targetBytes)`, a durable marker store (`SharedPreferences.commit`, `NSUserDefaults`), Android exit reasons, iOS terminate flag |
| `patches/llama.rn+*.patch` (pending POC-274) | load tripwire in llama.rn's JSI progress callback; `initLlama` params `tripwire_*` |
| `ttsRuntime` (`src/services/tts/`) | `activeEngineId` is observable, so observers reading `getActiveEngineId()` re-check when an engine loads or is released. Target: `acquire` / `release` call `MemoryStore.setResident(residentNow())` with no check and no prompt, so the marker includes a voice engine loaded for auto-speak |
| `src/utils/ggufHeader.ts` | bounded HTTP range reader, reused for an undownloaded model's metadata. `readLocalGGUFTensorTail` reads a downloaded file's `token_embd.weight` descriptor, each named tensor's offset and the next tensor's, and whether `output.weight` exists from the tensor-info section only, backwards from `data_offset`: 2 `RNFS.read` calls, the 24-byte prefix and ≤ n × 119 + `alignment` bytes |
| Callers | `ModelStore.checkMemoryAndConfirm` and `initContext`, `useMemoryCheck` (model card, HF file card), `MemoryRequirement`, `IncreaseContextSheet` and `ChatView`'s context CTA, `PalModelStep/modelOffer`, `ASRStore.captureMemoryFit`, `useVoiceMode.checkMemoryAndEnter` / `VoiceMemorySheet`, `__automation__/voiceAutomation`. TTS activation is not a caller: a resident engine is counted in every set |

## How it works

**Today's module.** A caller builds a set, `withAdded(residentNow(), {chat: proposeChat(...)})`, names the operation whose rule it keeps (`load` also serves the Pal offer, `badge`, `context` for the sheet and chat button) and maps the `MemoryCheck` to its own reaction. The proposal replaces the resident chat slot, so a loaded context is never counted beside its replacement; a resident TTS engine and the paired draft are counted on every model surface. `MemoryRequirement` shows `need({chat: proposal})` alone: the model with its draft, without TTS. Speech (pending #1147): dictation checks `withAdded(residentNow(), {stt: selectedTier})` with its accepted need; voice entry checks `withTtsSwap(withAdded(residentNow(), {stt: tier}), voice.engine)`, because Whisper preloads before the engine swap, so the outgoing engine sits beside it at the peak; both use `speech` and map `unavailable` to proceed, logged. A resident TTS engine is counted in both. Phase C swaps `budget.ts` and `policy.ts`, keeps `memoryDeps` in step with what the budget reads (`__tests__/deps.test.ts` fails otherwise), and keeps sets, need and callers.

**Resident set** (pending POC-274). A caller asks about `withAdded(residentNow(), component)`: everything already in memory (the loaded context, a TTS engine kept for auto-speak, a pinned Whisper tier) plus what it is about to add.

**Need** (pending POC-274). `need(set)` sums rows in one unit: bytes the components add above what is resident before them. A chat row's basis, best first:
1. `engine`: llama.rn's no-alloc dry run (`common_get_device_memory_data`). It runs with the load's lazy mode, and its breakdown counts lazily read tensors as host model memory, so this basis must subtract them itself.
2. `gguf`: the formula over local metadata or the remote header. Today's `gguf` basis is `getModelMemoryRequirement`. It counts what the load holds resident: weights at file size (less `lazy_bytes` while loads send `lazy_mode: 'on'` and the architecture is in `LAZY_TENSORS`, both platforms and both mmap modes), on Android a tied embedding's second copy, KV per layer over `block_count − nextn_predict_layers` (times `num_loops` for a looped architecture), recurrent state, and compute. Compute is counted as written on Android (attention + mask + graph + one logits row) and as reserved on iOS (max(vocab × ubatch × 4, attention) + mask + graph). On top of that it adds headroom = n_vocab × `NON_BUFFER_BYTES_PER_VOCAB_TOKEN`. The whole GGUF total (buffers, headroom, projector and draft ×1.1, checkpoint budget) is then multiplied by the fit margin `PRE_PROBE_FIT_MARGIN` = 1.05 on both platforms; the `size` path keeps its own factor.
3. `size`: file size × the measured factor, when no header can be read.

Whisper and TTS rows are their measured `runtimeBytes`. The need is the full need: every KV page counted as written, because a long chat writes them all.

**Probe** (pending POC-274). `probeMemory(target)` maps anonymous memory in 64 MB chunks and fills each with incompressible data, up to `target`. After each chunk it reads its own pressure signal and stops at the first one. Then it unmaps everything and returns `reachedBytes` and why it stopped (`target`, `pressure`, `map_failed`).
- **Android signal:** either one stops it:
  - the app's own `VmSwap` grew more than 150 MB since the probe started. Incompressible pages that go to zram are real pressure, which is what lmkd acts on. This catches the S23.
  - `MemAvailable` fell below 0.25 GB. This catches phones whose lmkd kills before the kernel swaps app pages (OnePlus 6: own swap stayed 0, killed at 0.04–0.11 GB, safe when stopped at 0.25).
- **iOS signal:** `kern.memorystatus_level` (system free memory, %) below 15. Measured on the iPhone 13 Pro: kills happened at 3–8 %, a survivor ran at 8–9 %, and three probes stopped at 14 % unharmed. They reached 2.38–2.75 GB, between a survivor (1.9 GB resident) and a kill (3.3 GB). `os_proc_available_memory()` below 300 MB stays as a backstop. Own compressed growth is not a signal on iOS (see Traps).

The memory is back within one 250 ms sample of the probe ending. The probe takes 2–6 s.

**Capacity** (pending POC-274). What this phone gave the app, in the need's unit:
- the lowest `reachedBytes` among the last five probes that stopped on pressure on this OS build;
- before the first such probe, the prior: 0.45 of total RAM. That sits below the measured kill line on all three phones (S23 0.47, Pixel 9 0.53, OnePlus 6 ~0.67).

A probe that reached its target raises nothing: it only proves that target. A recorded kill caps capacity below `need(killedSet)`. Survivals teach nothing, since the probe measures directly.

**Check** (pending POC-274). `check(set)` returns:
- `wont_fit`: need > total RAM;
- `fits`: need ≤ capacity;
- `check`: anything in between. Badges and the download sheet show "may not fit".

It also returns `killedBefore` when a recorded kill's set needed no more than this one.

**Load and entry path** (pending POC-274).
- `fits`: load, with the tripwire.
- `check`: show "Checking memory…" and run `confirm(set)` (the probe, target = need).
  - Reached: load, with the tripwire.
  - Short: `tight`. The sheet gives real figures ("this phone gave 4.6 of the 5.4 GB it needs right now") and offers:
    - the largest context whose need ≤ `reachedBytes`;
    - Continue anyway (loads without the tripwire);
    - Cancel.
  - It is firm when `killedBefore`: it says the app closed last time, and Cancel is the default.
- `wont_fit`: refuse.

The probe runs only after the user acts (a load, a voice entry). Never in the background: it makes Android reclaim other apps' memory, as the load itself would.

**Tripwire** (pending POC-274). `initLlama` gets `tripwire_swap_kb`, `tripwire_floor_kb` and `tripwire_remaining_kb`. llama.rn's progress callback reads `/proc/self/status` and `/proc/meminfo` on each call and returns `false` (llama.cpp aborts the load) when either:
- own swap grew past the limit;
- at progress 1.0, `MemAvailable` minus the KV and compute still to allocate falls below the floor.

The abort frees the memory at once, and the app shows the same choices as `tight`. On iOS the tripwire reads the same `memorystatus_level` floor; this is unproven on a device, since iOS load kills give under 1.2 s of any signal.

**Kills** (pending POC-274). The marker records the resident set natively and synchronously on every residency change (see Contracts). On launch, a marker classified as a `kill` caps capacity and sets `killedBefore`.

## Contracts and invariants

Enforced by the phase B module:

- **A failed check never cancels a load.** `checkMemoryAndConfirm` treats `unavailable` and a rejection as no memory issue, logs it, and still shows the multimodal warning. Elsewhere `unavailable` is: no badge, a won't-fit stop with no figure, a hidden chat button, a skipped Pal offer candidate.
- **Pass-through.** The only read of `memoryEstimateSettings` outside `ModelStore` is `proposeChat`, which passes the whole object (only `n_ctx` overridden) and the store's model, projector and draft records with their `ggufMetadata` (`passThrough.test.tsx`). An estimator field reaches every surface without a module change.
- **Today's numbers.** With no draft, offer projector or resident engine, every model surface's status and figures equal the per-surface rules frozen in `__tests__/parity.test.ts`; so do dictation (with its accepted need) and voice entry's status, rows and figures, failed total reads included (pending #1147).
- **Observers read their inputs in render.** The badge, sheet and chat button call `memoryDeps(model)` in the render body and spread it into the deps of the memo or effect that runs the check: every store and runtime value the budget and the resident set read (calibration, `loadedModelBytes`, the active TTS engine, the paired draft id). No caller lists a fit input itself; read only inside a memo or effect, an input drops the subscription. `__tests__/deps.test.ts` fails when the budget or resident set reads a value `memoryDeps` does not.
- **Calibration and resident slots are read when the check is called**; nothing is cached across calls, so the auto-reload check sees the ceiling its release raised (`model-loading.md`, Contracts).

Target, all pending POC-274: none of these is enforced on `main` yet.

- **One decision.** No caller compares bytes or reads RAM to decide fit; every status comes from `check()` / `confirm()`. The exceptions are display-only reads (usage stats, benchmark device card, error report) and the named exceptions under Traps.
- **Whole set.** A check counts everything resident, plus what is being added. The probe runs with that resident set already in memory, so its target is only what is being added. A pairing that fits voice mode fits dictation, because dictation's set is a subset.
- **Refuse only above physical RAM.** `wont_fit` iff need > total RAM. `tight` and a tripwire abort always offer Continue anyway / Try anyway. On iOS, mmap'd weights are left out of the need for the refuse test only: an mmap'd model larger than RAM loads and pages. That exclusion removes the weights row (`model.size − lazy_bytes`), not `model.size`, or the lazy tensor is subtracted twice.
- **Release before probing.** A load that replaces a model releases the old context first, so the probe sees the memory the new one will use.
- **A missing input never refuses.**
  - An unreadable total RAM uses the last known value; if none is known, the status is `check`.
  - A probe that throws or cannot read its signal returns `tight` with no figures.
  - A tripwire that cannot read `/proc` does not fire.
- **One unit.** Need, capacity, `reachedBytes` and kill caps are bytes added above what was resident before them.
- **Kills are asymmetric.** Only a kill lowers capacity; nothing but a probe raises it. Boundary kills are random (3 of 15 on the S23 at one pairing; S23 Qwen3-4B 4k killed 2 of 3).
- **Capacity is a pure function** of the prior, the probe log and the outcome log, for the current OS build and llama.rn version. A bump drops probes and kills together.
- **Classification before residency.** `ready` precedes any `setResident` and any `check`. Background, terminated and unknown exits teach nothing.
- **Launch classification.** A marker that is non-empty, `foreground` and not `terminated` is classified by the first matching row:

  | # | Evidence | Outcome | Caps capacity |
  | --- | --- | --- | --- |
  | 1 | Reboot since the marker (boot count / boot time) | `unknown` | no |
  | 2 | Android 11+: `ApplicationExitInfo` matched by pid and time. `USER_REQUESTED`, `PERMISSION_CHANGE`, `PACKAGE_UPDATED`, `ANR`, `EXIT_SELF` | `unknown` | no |
  | 3 | Android 11+: `REASON_LOW_MEMORY` | `kill` | yes |
  | 4 | A crash (Android `CRASH*`; a JS fatal or native signal mark) with pressure evidence | `memory_crash` | as a kill |
  | 5 | A crash without pressure evidence | `crash` | no |
  | 6 | No crash mark, with pressure evidence: Android `REASON_SIGNALED` / `OTHER`, Android < 11, iOS | `kill` | yes |
  | 7 | Anything else | `unknown` | no |

  **Pressure evidence** is the app's own sample at the last checkpoint (load done, first reply, voice entry):
  - Android: own swap growth above the probe limit since the load;
  - iOS: a memory warning;
  - either platform: need > capacity.
- **Durable marker, fail open.** The marker is stored natively and synchronously under its own key, never through `makePersistable`. A failed write logs and never blocks the allocation. The outcome log keeps one latest record per set identity and outcome.
- **Single writer.** `MemoryStore` alone writes probes, outcomes and the marker. `ModelStore` writes GGUF metadata and nothing about capacity.
- **Every constant has a measured reason beside it.** That covers the 0.45 prior, the 64 MB chunk, the 150 MB swap stop, the 0.25 GB `MemAvailable` stop, the iOS 15 % level stop, the tripwire limits, the size factor and `runtimeBytes`. A constant without one fails review.
  - `NON_BUFFER_BYTES_PER_VOCAB_TOKEN` is 384. Measured on the host as RSS above llama.cpp's buffers at load: 170–451 B per vocab token across 12 GGUFs, the same at 2k and 16k. A full context fill never touched the extra allocations made at context init. One device cross-check: Pixel 9, Qwen3-1.7B at 2k, +40 MB measured against 58 MB from the constant.
  - `PRE_PROBE_FIT_MARGIN` is 1.05 on the whole GGUF total, an operator ruling that replaces margin 1.0. S23 in-app, Qwen3.5-4B Q4_0 with vision off, 4.326 GB ceiling: 9216 and 11264 survived, 12288 and 14336 were killed (2 cold tries each). The estimate itself was above measured use and fit all four (4.06 at 11264, 4.13 at 12288); ×1.05 on the total (4.27 / 4.34) warns from 12288 and matches all 8 outcomes. ×1.05 on the buffers only (the earlier `max()` form) still said fits at 12288, and ×1.1 warned at 11264. Accepted costs: the Redmi 12C Qwen3.5-0.8B 2k survivor (0.986 vs a 0.973 GB ceiling) and the Pixel 9 runner point now warn. The per-family accuracy band (−5 % … +10 % of llama.cpp buffers plus overhead) is checked on the estimate before the margin.

## Traps and decisions

- **Operation, not set, picks the rule in phase B**. Six surfaces had six fit rules (cold fallback only at load, 0 line on a cold badge, total 0 while the sheet's read is pending). One zone rule over a per-operation table reproduces all of them; picking the rule from the set's contents moved cold badges. C drops the operation.
- **A resident engine can be counted twice**. The fit line is a stored free-memory sample; one taken after a release while an engine was loaded already excludes it. Rare and conservative; the probe replaces the sample.
- **The load check reads total RAM even when calibrated**, which `main` skipped; it only widens the `tight` band and costs one native call.
- **No fit line is a result, not a failure** (pending #1147). The speech row has none on Android when total RAM can't be read and on iOS when `availableMemoryCeiling` is 0 or unset: `fitBytes: null`, status `fits`, and the voice sheet gets no rows. The old `[asr] memory read failed` warning is gone; only `unavailable` is logged.
- **`forceMemoryBand` reads the budget's shape** (pending #1147). The e2e helper (`__automation__/voiceAutomation.ts`) sizes the chat model from `budgetFor('speech', total)` returning `{fitBytes: number | null, totalBytes}` and writes nothing when there is no fit line. Phase C's swap must keep that shape or edit the helper.
- **Jest stubs `checkNow`** (`jest/setup.ts`, resolves `fits`) for every suite; the other exports resolve lazily through getters, because the real module imports the store, which imports this module. A suite that tests a decision sets `checkNow` to `jest.requireActual(...).checkNow`.

- **Free memory read before a load does not predict an Android kill.** lmkd clears background apps for the foreground app, so the line is set by the phone, not by what else is open. On the S23, 3.9 GB of cached apps did not move it (2k survived with and without). This is why the stored `availMem` ceiling and a live `availMem` read both fail, and why the probe writes memory instead of asking.
- **The line is a different share of RAM on each phone.** S23 (7.4 GB) dies at ~0.47; Pixel 9 (11.85 GB) at ~0.53. No fixed share fits both, which is why capacity is measured.
- **Simple in-app signals do not carry across phones.**
  - Own swap predicted every S23 kill, but the Pixel lives with 2 GB of it: untouched KV pages are zeros, which zram stores almost free.
  - A `MemAvailable` floor alone fails too: the Pixel survives at 0.24 GB (0 during a probe), the S23 dies near 0.5 GB. Swap alone is blind on the OnePlus 6, which never swaps app pages. Only the pair is safe on all three, and the floor costs the Pixel ~1.1 GB of capacity (3.6 instead of 4.7 GiB): loads in that band get the `tight` sheet, not a refusal.
  - Probe chunk time (stop after two chunks 3× slower than the first ones) does not work. On the Pixel it spikes 2–3× with GBs free; on the OnePlus it stays under 3× until lmkd kills the app (2 of 3 runs).
  - `ActivityManager.lowMemory` triggers at 390 MB on the S23, after kills start.
  - PSI (`/proc/pressure/memory`, lmkd's own input), `/proc/vmstat` and zram stats are denied to apps.

  The probe is comparable across phones because it writes incompressible data: its swap growth is real.
- **"Loaded" is not "safe".** The S23 loaded Qwen3-4B at 4k, the kernel swapped the idle weights out, and the first reply was killed. One reply also flatters large contexts (Pixel 16k/24k survived one reply with mostly untouched KV). Hence the probe targets the full need.
- **The tripwire cannot see the KV phase.** llama.cpp calls the progress callback only while loading weights. KV and compute are allocated afterwards, in context init, with no callback. The S23 at 8k was killed there with the tripwire armed. The probe covers that phase; the progress-1.0 floor check narrows it.
- **The probe costs background apps.** lmkd reclaims cached apps to give the probe its memory, as it would for the load. That is why it never runs in the background or on a timer.
- **The probe is a lower bound where lmkd is slow.** It allocates in 2–6 s; lmkd and kswapd reclaim cached apps over longer. On the Pixel 9, Qwen3-4B at 16k with every KV row written held 6.3 GB resident with no swap and survived, against probe capacity of 3.6 GiB (floor) or 4.6–5.0 (swap only). On the S23 and OnePlus the probe stopped within one chunk of the kill. The cost is false `tight` warnings on phones like the Pixel, never a refusal.
- **The probe varies.** S23 runs reached 3.28–4.00 GB, Pixel 9 4.85–4.98. Capacity takes the lowest recent, so the fast path is never wider than the worst observed run.
- **Arrays in metadata.** `head_count_kv` is per-layer on hybrids (LFM2: `[0,0,8,…]`). A scalar parse returns NaN, and the old fallback to `n_head` counted KV on every layer: LFM2.5-8B at 16k was estimated at 9.5 GB against 6.7 GB measured.
  - `vocab_size` is often absent (Gemma, Qwen3.5). The real vocab is the length of `tokenizer.ggml.tokens`; an arch default halves the compute buffer. The "per-architecture compute extra" seen on Phi-4-mini and Gemma is that vocabulary. With the real vocab, one generic compute formula covers all 20 measured GGUFs: −2.6% … +2.9% of the Android need as resident (buffers, tied copy, written compute, overhead) and −3.2% … +3.5% of the iOS reserved buffers plus overhead.
  - These keys decide which layers hold KV: SWA patterns (a bool array, a period, or the per-architecture default: gemma2 2, gemma3 6, gemma3n 5), `attention.recurrent_layers` (which wins over `full_attention_interval`, which defaults to 4 for qwen35, qwen35moe and qwen3next), and `shared_kv_layers`. An unknown architecture with a window and no pattern counts every layer as global, an upper bound that also matches phi3, which ignores its window.
  - Metadata parsed before per-layer fields existed carries no `metadataVersion` and is re-read (`model-loading.md`, Contracts).
  - **A looped architecture runs its blocks `num_loops` times, each pass with its own KV**. llama.cpp's `n_layer` is then `block_count × num_loops` and every per-layer key is tiled per pass; reading `block_count` alone left Nanbeige4.3-3B (22 blocks, 2 loops) half its KV short: −5 % at 2k to −23 % at 16k, enough for a Galaxy S23 to pass a 4k load into an lmkd kill. Only `nanbeige` reads the key in the vendored engine (`src/models/nanbeige.cpp`), so `LOOPED_ARCHITECTURES` gates the parse, and a key on any other architecture is ignored. On a llama.rn bump, grep vendored `src/` for `LLM_KV_NUM_LOOPS` (and other writes of `n_layer_all`; granite-switch's +1 router layer is not a loop) and update the set with a `GGUF_METADATA_VERSION` bump. b13151 adds `inkling2_loop`, which loops on its own keys (`loop_start/end/count`, `n_layer_all = n_phys + (passes−1)·(core_end−core_start)`); the estimate counts its KV over `block_count` only, an undercount for a model that could not load before 0.13.0. Not modelled; reported for filing (pending TASK-20261214-1049).
- **With flash attention off, compute grows with context**. Without flash attention llama.cpp materialises the attention matrix: from 2k to 16k, Qwen3-1.7B goes from 329 to 572 MiB and LFM2.5-1.2B from 158 to 1082 MiB. With flash attention on, compute stays nearly flat. Android's default is `off`. Android `auto` is counted as off, an upper bound: on the host CPU `auto` resolved on, but this is unproven on a device. iOS `auto` is counted as on.
- **A tied embedding is resident twice on Android**. A GGUF without `output.weight` reuses `token_embd` as the output matrix. llama.cpp loads it once for the input lookup and again in the CPU backend's repack buffer, because the two uses want different buffer types. Measured on a phone, the copy equals the tensor's bytes: Qwen3.5-2B +397.9 MiB, LFM2.5-1.2B +105.0, Gemma 3 1B +306.0. 18 of the 20 fixtures are tied. A host build that does not repack shows one copy, so host buffers alone understate Android. The copy exists only for types the ARM repack takes (Q4_0, Q4_K, Q5_K, Q6_K, Q8_0, IQ4_NL, MXFP4, Q1_0, each with a row multiple). `no_extra_bufts` disables the repack, so it counts 0. The descriptor comes from an Android-only tail read of the tensor-info section, because `loadLlamaModelInfo` returns no tensor list, only `version`, `alignment` and `data_offset`. GGUF has no end record, so the read leans on what `gguf_init_from_file` already enforced (unique names under 64 bytes, ≤ 4 dims, offsets chained by `alignment`): of the candidate ends in the last `alignment` bytes, exactly one must have n entries behind it with offsets falling to 0, each entry with exactly one layout and a name of bytes 0x21–0x7E. Each position is parsed once and cached with its chain facts, so the work is linear in the window, whatever the padding holds: at most `alignment` + ⌊window/8⌋ + 1 positions. n ≤ 1024 and `alignment` ≤ 1024 cap the window at 120 KiB, so no input costs more than one short task (every text model read has ≤ 727 tensors and alignment 32; only projectors, never scanned, exceed 1024 tensors). A name scan stops at the window's first 8 bytes. A step budget per candidate end cannot tell a crafted padding full of fake entries from a valid file at a large alignment, whose earlier entry ends fall among the candidates: it refused valid files. More than 1024 tensors, `alignment` above 1024, a short read or an ambiguous tail fails the scan. A failed scan leaves `tied_embd_bytes` absent, and Android then counts V × E × 34/32 (the Q8_0 size), capped at the file size. Phones without dotprod skip the repack and are slightly overstated. iOS counts 0 (unproven).
- **Reserved compute is not need on Android**. llama.cpp reserves vocab × ubatch logits rows, but chat writes one row per ubatch, and the CPU backend pages in only what the graph writes. On a phone, 51–88 MiB of 158–1082 MiB reserved were written after a 700-token prompt. After a full-context fill on the host, written compute matches attention + mask + graph + one row within a few percent; with flash attention on it runs 15–32 MiB above, which is under 3% of the total. Metal allocates its buffer `vm_allocate`d, no-copy, in a residency set, so iOS keeps the reserved figure until a device run shows otherwise.
- **An overstated need is a false refusal.** With the probe targeting the need, an estimate 10% high refuses what fits (S23 Qwen3-4B at 3k: the probe gave 3.31 of a 3.35 GB estimate; 3k survives unguarded). The estimator fix lands before the probe. With the tied copy counted, the estimate there is 3.34 GiB: below the previous 3.35, above that run's 3.31 reach. The ×1.05 fit margin makes the fit number 3.51 GiB, above both, still under that S23's 4.326 GB ceiling. Closing that gap is left to the probe's own measurement.
- **iOS kills are system thrashing, not the per-process limit.** On the iPhone 13 Pro every kill was a jetsam system kill (`vm-pageshortage`, `proc-thrashing`, `fc-thrashing`), never `per-process-limit`, with `os_proc_available_memory` anywhere from 0.12 to 2.7 GB. With mmap on it read 2.85 GB while `memorystatus_level` was 4–6 %. 4k with mmap off was killed idle, 2.5 min after the reply. iOS compresses the app's own pages as soon as the system level drops (24–29 %, harmless): a probe that stops on its own compressed growth reaches 1.0–1.44 GB, below the 1.9 GB that 4k with mmap on keeps resident and survives with. Dispatch pressure and memory warnings never fired during a probe, and a load-time kill gives under 1.2 s of any signal.
- **iOS need includes the weights.** `os_proc_available_memory` barely moves when mmap'd weights load (4.2 → 3.7 GB with a 4.3 GB file, iPhone 13 Pro). The split waits for the iOS device run.
- **Lazy tensors are counted out, per file**. A tensor the architecture marks lazy (Gemma 4 E2B/E4B's `per_layer_token_embd.weight`, 1.50 / 1.80 GiB; b13151 also marks `hy_v4_flash`'s, listed to mirror the engine, no phone-sized model (pending TASK-20261214-1049)) is mapped from the file and never copied, so the weights row leaves it out. Its size comes from the file's own tensor list: the same tail read finds the named entry, and the gap to the next entry's offset (to the data end for the last) is its padded size, which gguf's offset chain makes exact; no ggml type table. The read runs on iOS only for a listed architecture. More than one entry, a size ≤ 0, a size or sum past the data, an unlisted architecture or a failed read store no `lazy_bytes` and the estimate counts full size; a stored value outside [0, `model.size`] or for an architecture since dropped from the table is ignored. Projector, paired draft (it loads lazily too, an overstatement), the no-metadata `size` path and an undownloaded file keep full size. The sanity guard compares the need with the resident weights, not `model.size`, or a 1.6 GB subtraction would fall back to size × 1.2. On iOS with mmap on, the tensor was already file-backed with lazy off; lazy on only stops prefetching it, so the drop shows in resident pages, not in `phys_footprint`; with mmap off (Android default) it is the whole heap copy.
- **mmap is an input, not a policy.** `use_mmap` is a user setting whose default resolves to off on Android and on on iOS. Weights become evictable only when the effective mmap is on and nothing copies them: no OpenCL, Hexagon or CPU_REPACK (Q4_0 / IQ4_NL). Any change to that rule comes from a measured mmap study and changes `need`, not the policy.
- **No phone-size tiers in memory decisions.** The prior is a share of this phone's own RAM, and the probe replaces it. `stateCacheBudgetMb` and any remaining RAM-threshold gate are named exceptions until moved onto `check()`.
- **iOS signal marks use a pre-opened file descriptor.** `NSUserDefaults` is not async-signal-safe, so a crash handler that writes through it can deadlock or write nothing. A watchdog kill (`0x8badf00d`) leaves no mark; if a memory warning preceded it, it is misclassified as a kill. This is accepted: the cost is one firmer warning.
- **Projector and MTP runtime are measured, not derived.** Gemma vision ran ~1.1–1.3 GB above the estimate on both device points, and the bench archive holds no clip buffer size. The formula carries a measured term per projector family until the engine reports it.

## Verification

- **Unit, today's estimate**: `src/store/__tests__/ModelStore.memoryEstimate.test.ts` enters through `fetchAndPersistGGUFMetadata`. It checks every captured GGUF on Android against full-fill written compute plus the tied copy, at 2k and 16k, and on iOS against the reserved buffers at every captured context. It also covers the tensor scan and the stored-metadata refresh, and the lazy-byte read over real Gemma 4 E2B/E4B (Q4_0, Q4_K_M) and Gemma 3n tails (`jest/fixtures/gguf-memory/tails/`) on both platforms: 1,614,807,040 / 1,937,768,448 bytes, none for Gemma 3n, no iOS read for a non-lazy architecture; Gemma 4 references leave the lazy tensor out. `src/utils/__tests__/memoryEstimator.test.ts` covers hostile metadata and descriptors, the tied copy, the paired draft and purity, and `lazyTensorBytes` (duplicates, out-of-range spans, prototype-key architectures) and the subtraction's gate (`LOAD_LAZY_MODE` `'auto'` subtracts nothing). `src/utils/__tests__/ggufHeader.test.ts` tail-reads two captured headers, also rewritten to alignments up to 1024, and a crafted deep-walk tail, and rejects bad tails (layout limits, short read, ambiguous or decoy ends). The Android references are constructed (host buffers plus the tensor's bytes); the device check is the memory-profile run on the CI APK.
- **Unit, phase B**, in `src/services/memory/__tests__/`: `memory.test.ts` (sets, need, each operation's rule), `parity.test.ts` (frozen per-surface rules over os × calibration × total × needs at every fit line and total and one byte above), `seam.test.tsx` (stubbing `budget.ts` or `policy.ts` alone flips badge, offer, sheet and chat button; a calibration change re-checks every mounted surface), `deps.test.ts` (`memoryDeps` observes every value the budget and resident set read), `passThrough.test.tsx`; the load path in `src/store/__tests__/ModelStore.memoryCheck.test.ts`. Speech (pending #1147): `parity.test.ts` also freezes dictation and voice entry through the real `ASRStore.captureMemoryFit` and `readTotalMemory`; the seam cases for dictation and voice entry are in `ASRStore.test.ts` and `useVoiceMode.test.ts`; the forced bands against their previous writes in `voiceAutomation.test.ts`.
- **Unit (pending POC-274)**, in `src/services/memory/__tests__/`:
  - `ggufNeed` over verbatim GGUF headers: dense, Gemma 3, Gemma 4 E-series, LFM2, LFM2-MoE, Qwen3.5, Qwen3-VL with its projector, and a draft pair;
  - `check` zones, missing inputs and `killedBefore`;
  - `capacity` over probe logs (lowest recent, target-reached probes ignored, kill caps, OS build bump);
  - `confirm` mapping each probe stop to `fits` / `tight` and the fitting context;
  - classification over every row of the table.
- **Device, Android** (CI APK): an unguarded and a guarded context sweep per phone, on a Galaxy S23, a Pixel 9 and a ≤ 6 GB phone. Guarded runs: zero kills, refusals only where the unguarded run was killed or the full need exceeds the probe.
  - Tripwire abort: forced with a context the probe refuses, via Continue anyway; the app stays up.
  - Kill path: Continue anyway past a `tight` sheet until lmkd kills; on relaunch, `kill` is recorded and the next check is firm.
  - Voice: Gemma 3 4B with Whisper Base and a voice resident.
  - Nothing recorded: a background kill, an Android swipe-away and an iOS app-switcher swipe.
- **Device, iOS:** iPhone 13 Pro, the same sweeps; force jetsam with a large `n_ctx` and `use_mmap` off.
- **e2e:** `tts-memory-profile`, `memory-profile`, the voice specs. The forced states in `voiceAutomation` go through `check()`.
