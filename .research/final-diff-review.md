# Final diff review — working tree vs HEAD (12 files)

Scope: `git diff HEAD` in full context (controller lifecycle + AFM delegate/completion,
InputEngine all commit paths, DataDownloader locking, FreqTracker idle rebuild,
yabomish.sh signing, tools/all_platforms.sh, tools/release.sh, prefs clamps).
Cross-checked against `.research/review-014-015.md` (Findings 1–14) and
`.research/afm-fix-changelog.md`. `bash -n` clean on all three shell scripts.
No builds/tests run.

**Verdict: SHIP.** No P1/P2 introduced. Both prior P1s and both P2s are confirmed
fixed in code. Five P3 findings below (two are residuals of pre-existing mechanisms
the diff touches but does not worsen; none blocks commit).

---

## Findings

### F1 — P3 — Stale-session `deactivateServer` bumps the shared `_afmGen`, can spuriously kill the new session's pending AFM
**File:** `YabomishIM/Sources/YabomishInputController.swift:488` (stale branch) + `:1602-1603`

```swift
// stale branch (activeSession !== self):
invalidateAFMSession()   // ← Self._afmGen += 1 (static, shared)
resetEnglishSuggestState()
```

`invalidateAFMSession()` unconditionally bumps the static `_afmGen`. The stale
branch is taken precisely when the new session's `activateServer` already ran
(`activeSession = B`). Ordering B-activate → B types first char (AFM scheduled,
gen gB) → A's delayed stale deactivate bumps gen → B's completion fails every
`gen == Self._afmGen` guard and is silently dropped. Self-healing (next commit
re-schedules), feature is default-off/cosmetic, and the window is narrow
(stale deactivate normally lands within ms of B's activate, before a keystroke).

The bump is also redundant for A itself: every A-side display path now checks
`Self.activeSession === self` (`engineDidAFMSuggest:1612`, `afmComplete26`
entry/final/variant guards, `afmRearmIfNeeded`), and the stale branch already
cancels A's own `afmPendingWork` via the same call.
**Fix:** in the stale branch, cancel/clear own instance state without bumping
`_afmGen` (e.g. `bumpsGen: Bool` param, bump only when `activeSession === self`),
or drop the gen bump there entirely.

### F2 — P3 — Record-only commit paths update AFM context but never invalidate the pending AFM (Finding 6 residual)
**Files:** `InputEngine.swift:416` (same-sound step 2), `:533` (pinyin select),
`:676` (` ,,LH`), `:779` (` ,,H`); mechanism at `YabomishInputController.swift:1611`

These paths now call `recordCommitForAFM` (context correct) but neither trigger
nor bump gen, so an AFM scheduled by the previous ordinary commit still fires
with the pre-commit context (gen unchanged, same active session, composing
empty). Same effect when a trigger fires with empty context (newline snippet /
multiline `_commitText`): `recordCommitForAFM` clears `_afmContext`, then
`maybeTriggerAFM` calls `engineDidAFMSuggest(context: "")`, whose
`guard !context.isEmpty` (:1611) returns **before** the gen bump — the
changelog's "觸發 bump gen 使前一筆以新語境重排" only holds for non-empty context.

Pre-existing mechanism (same-sound/pinyin never invalidated pending AFM before
this diff), not worsened — snippet path (non-newline) is now fixed properly.
User-visible effect bounded: one stale-context suggestion panel, default-off
feature, dismissible by typing. **Fix direction:** a delegate invalidate hook
for record-only paths, or move the gen bump above the empty-context guard and
have record-only paths signal invalidation explicitly.

### F3 — P3 — `sign_app` swallows all codesign diagnostics; double failure still prints [OK] and installs
**File:** `yabomish.sh:76,79,84`; install verify `:276-281`

Both attempts' stderr → `/dev/null`; final fallback is `|| true`. If Developer-ID
signing fails the generic warn fires (per app — not gated by `SIGNING_WARNED`,
unlike the no-identity branch, so IM+Prefs+wrapper can warn 3×), and if the
adhoc fallback also fails there is **no** message at all; `build_im`/`build_prefs`
print `[OK]` and `install_im` proceeds with only an Identifier-mismatch warn
(warn-only install is pre-existing, but the pre-diff install codesign at least
showed stderr via `2>&1` — diagnosability regression). Failure requires codesign
to fail twice (normal path: linker adhoc is superseded by the build-time sign),
and the install-time Identifier check still catches the macOS-27-relevant case.
Side note [INFERENCE]: the dev wrapper's main executable is a bash script
(`launch`), not Mach-O — if codesign rejects it both attempts fail silently and
the wrapper stays in its pre-diff unsigned state (no regression; the TCC-identity
benefit simply won't apply to the wrapper).
**Fix:** capture codesign stderr into a var and include it in the warn; consider
`err` when both attempts fail for the IM bundle.

### F4 — P3 — Identity auto-detection is narrower than its comment; resolved once at script load
**File:** `yabomish.sh:57-69`

Comment (:57-62) promises Developer ID “（或自建開發憑證）”, but
`resolve_signing_identity` only greps `Developer ID Application` — a self-signed
codesigning cert (the usual free stable-signing trick) is found only if the user
exports `DEVELOPER_ID`. Resolution also happens once at load (:69): locked
keychain or running the script under `sudo` yields empty → adhoc fallback all
run (safe fallback + one-time warn, so impact is "no benefit", not breakage).
**Fix:** broaden the grep (any `codesigning` identity not Apple Development) or
correct the comment to say DEVELOPER_ID-only for self-signed certs.

### F5 — P3 (nit / remove) — Temporary `openPrefs` stack-trace logging left in the diff
**File:** `YabomishIM/Sources/YabomishInputController.swift:326-329`

Every prefs open (menu or `,,P`) now allocates `Thread.callStackSymbols.suffix(14)`
joined string + DebugLog line — investigation scaffolding ("追查設定程式不定時
自行跳出"), not needed for the fix batch. No functional risk (not a hot path).
**Fix:** delete before commit, or keep only if the investigation is still open.

---

## Areas checked and clean

### 1. AFM per-instance conversion (focus 1) — Finding 2 (P1) confirmed fixed
- Zero remaining `Self.afm*` references except the intentional static `_afmGen`
  (declaration `YabomishInputController.swift:91`); `afmSessionStyle`,
  `afmPendingWork`, `afmLastSuggestion/Context/Time` are per-instance (:90-96),
  declared in the main class body (extension stored-property rule respected),
  mutated only by extension methods in the same file.
- `invalidateAFMSession()` (:1602-1607) bumps gen + cancels own pending + clears
  cache/context/time/style; called from `activateServer` (:403), stale
  `deactivateServer` (:488), active `deactivateServer` (:507). The prior
  "stale branch skips cleanup" hole and "activate doesn't reset" hole are closed;
  `afmLastContext/Time` are now cleared too (previously never cleared anywhere).
- Gen ordering: bump-then-capture at :1619-1620 with no suspension between, on
  the IMK main path; `afmComplete26` re-checks gen + `activeSession === self` +
  composing + English + secure at entry, after 1st `respond`, at each variant-loop
  top, and immediately before cache-write+show — no await between final guard
  and `engineDidSuggest` on `@MainActor`, so no check-then-act gap. Cache is
  written only after the final guard. Variant `respond` failures still fall back
  to already-obtained candidates.
- Threading: all `_afmGen` accesses are main-thread/@MainActor confined in
  practice (engine delegate calls under the engine's `NSRecursiveLock` from IMK
  key handling; completions `@MainActor`; activate/deactivate on main). No new race.
- **Re-arm breakage check:** `invalidateAFMSession` in `activateServer` does
  **not** break within-session re-arm — the cache is filled by completions that
  run after activation; activate only fires at session start (new client/app/
  field = new session by the codebase's own definition, and style was already
  deactivate-scoped pre-diff). `activeSession = self` is set (:400) synchronously
  before `invalidateAFMSession()` (:403), no suspension between.
- `engineDidAFMSetStyle` (:1633) has no session guard — harmless: it writes only
  the receiver's own instance state, and `,,AFM` key events can only reach the
  active controller's engine.

### 2. Entry guard `Self.activeSession === self` (focus 2) — no legitimate flow lost
- IMK guarantees `activateServer` before `handle(_:client:)`; `activeSession`
  is assigned at the top of `activateServer` (before any commit path is
  reachable), and every `engineDidAFMSuggest` origin is key-driven
  (`_commitText`/`_commitSnippet` via handle paths). First-activation ordering is
  safe. The only production host is this controller (tests use MockEngineDelegate,
  which takes the protocol's default no-op).
- Finding 4 (secure): entry bump+cancel (:1614-1617), completion entry/final
  guards, rearm guard — all present. Finding 7 (English): `maybeTriggerAFM`
  gate + controller entry/completion/rearm `!engine.isEnglishMode` — present.
  (Residual pending-not-cancelled nuance is F1/F2, P3.)
- Finding 3 (rearm): exact-equality gate `engine.afmContextText == afmLastContext`
  (:1707) via new lock-backed accessor (`InputEngine.swift:127`, recursive lock —
  safe from `engineDidDeleteBack` under engine `sync`); verified reachable in the
  backspace-to-prior-context flow (engine drops one context char → equality →
  rearm), and correctly blocked after any intervening commit.

### 3. recordCommitForAFM / maybeTriggerAFM (focus 3) — no double-count; paths mutually exclusive
- `_commitText` records exactly once (:1034) inside the single commit path
  (incl. `engineDidCommitPair` branch); `_commitSnippet` once (:1100) + triggers
  (:1101, bumps gen → prior pending rescheduled with new context).
- Zhuyin select routes through `_commitText` while `_isZhuyinMode` is still set
  at the trigger check (exit happens after) → correctly no AFM, as before.
- Same-sound/pinyin direct commits record once, after the delegate commit
  (controller `engineDidCommit` is synchronous insert-only; no reentry issue).
- Same-sound step 1 early-returns in `_commitText` before recording — correct,
  nothing reached the document. ` ,,LH`/` ,,H` multiline dumps clear context via
  the newline rule (:676, :779). Space/VRSF same-sound-step-2 via `_commitText`
  trigger ordering (autoExit clears flag before trigger check) is pre-existing
  and unchanged by the extraction.
- Pre-existing untouched gaps (not introduced, not counted against this diff):
  `InputEngine.swift:278` (full-width-space direct commit) and `:855`
  (`expandText` preset-text commit) still bypass AFM bookkeeping entirely.

### 4. DataDownloader lock discipline (focus 4) — Finding 1 (P1) + 11 confirmed fixed
- Every site balanced: `isDownloadInProgress` (:81-82, defer), `backoffRemaining`
  (:96), `recordFailure` (:103-105), `resetBackoff`/`setBackoffForTesting`
  (:120, :127), `ensureData` (:209-224 — both early returns now unlock **before**
  `completion`, backoff fix at :219), `finish` (:226-232 unlock before completion).
- `recordFailureLocked` (:110) has exactly two callers, both lock-held:
  `recordFailure` and `finish`. No recursive-lock deadlock risk (NSLock, never
  re-entered; `DebugLog.log` inside locked section does not call back).
- Controller gate now also checks `!isDownloadInProgress` (:439) — Finding 12's
  duplicate-toast path closed on the main thread (residual TOCTOU vs URLSession
  completion thread can still show one spurious toast in a narrow race, no
  deadlock, `ensureData` no-ops safely — accepted residual).
- FreqTracker idle rebuild (Finding 5): single self-rescheduling item; slot
  cleared at item start on the main queue, elapsed re-check reschedules remainder,
  `flushAll`/`reset` nil both item and `lastRecordAt`; no lost wakeup (record
  after slot-nil creates a fresh item), continuous-typing case flushes 30s after
  last record. Clean.

### 5. yabomish.sh signing (focus 5) — shell-correct; only F3/F4 above
- `bash -n` clean (all 3 scripts). Quoting correct throughout (`"$SIGNING_IDENTITY"`,
  `"$target"`, `"$ident"`, `"${IM_BUNDLE_ID}.prefs"`).
- `local` only inside functions (:64 resolve, :74 sign_app; `GOT_ID` in
  `install_im` pre-existing pattern with declaration/assignment split so
  `set -e` sees real status — and no `pipefail` in yabomish.sh, awk-last pipeline
  can't abort).
- `set -e` interactions: `SIGNING_IDENTITY="$(resolve_signing_identity || true)"`
  (:69) neutralizes the return-1 path; `sign_app` codesign in `if` condition +
  final `|| true` never aborts build; identity-failure warn branch can't abort.
- `SIGNING_IDENTITY` resolution timing is user-context at load (correct keychain);
  caveat is F4 (locked keychain/sudo → adhoc fallback, warned once).
- Identifiers verified against plists: IM `$IM_BUNDLE_ID` matches the
  variant-substituted Info.plist (signing runs after all PlistBuddy/sed edits,
  end of `build_im` :193); prefs `com.yabomish.prefs` matches
  `YabomishPrefs/Resources/Info.plist`; dev wrapper `${IM_BUNDLE_ID}.prefs`
  matches the generated wrapper plist (:372). Signing after swiftc/chmod in
  `build_prefs` (:250) — no post-sign mutation of signed bundles in any path.
- Install: copies the build-signed bundle, no re-sign under sudo (the point of
  the change); verification extracts Identifier (warn on mismatch = issue #16
  guard) and warns on `Signature=adhoc` (:279) — logic sound.
- `tools/all_platforms.sh` `cp -R` preserves the in-file bundle signature (no
  re-sign needed); `tools/release.sh` signing path untouched by this diff
  (already Developer-ID + `codesign --verify --deep --strict` in `sign_apps`).

### 6. Misc / consistency (focus 6)
- Finding 8: `"afm"` added to both `reservedPrefixes` copies
  (`CommaCommandRunner.swift:242`, `AIConfigValidation.swift:20`); copy-match
  test anchors the pair; GUI `hasPrefix` validation now rejects `afm*` keys.
  Residual (documented, pr/ai-consistent by design): a hand-edited exact-name
  text entry like `afmfoo` still wins via `customOverridesBuiltin` — accepted.
- Finding 9: `,,AFM`/` ,,AFMR` when disabled toast clearly and skip the delegate
  call (`InputEngine.swift:628-645`); `afmr` exact-before-`afm`-prefix order intact.
- Finding 10: clamps added at `Prefs.swift:139` load and both `PrefsStore`
  getters; SuggestionTab double divider removed; release.sh `-s` + `tables/`
  dir check (Finding 13) correct.
- zh-TW comments: all new comments consistently zh-TW, matching file style.
  Over-engineering: only F5 flagged for removal; `isDownloadInProgress`,
  `recordFailureLocked`, and the FreqTracker self-rescheduling item all earn
  their keep.

---

## Overall verdict: **SHIP**

Prior P1×2 (lock leak, static AFM leak) and P2×2 (rearm context, secure input)
verifiably fixed; no new P1/P2 introduced. F1–F5 are P3 polish/diagnostic items
for a follow-up commit, none blocking.
