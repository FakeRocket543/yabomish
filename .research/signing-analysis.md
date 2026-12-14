# Signing-pipeline analysis — brief for `.research/signing-analysis.md`

> **Persistence note:** this subagent has no file-write or shell-exec tool (read/grep/glob/search only), so the file could not be written and `security find-identity -v` could not be executed here. The full brief follows verbatim-ready; main agent should save it to `.research/signing-analysis.md` and run the verification commands in §6.

## 1. Pipeline: who signs what, when

### `yabomish.sh` (source install — all variants)

| Stage | Behavior |
| --- | --- |
| `build_im` | `swiftc` → `$IM_BUILD/<name>.appbuild`. **No codesign call.** Binary carries only the linker-default adhoc signature (Identifier = exe name). Variant handling (stable/dev/nano) only rewrites plist bundle ID/name/icons — identity handling is identical. |
| `build_prefs` | `swiftc` → `YabomishPrefs/YabomishPrefs.app`. **No codesign call.** Linker adhoc only. |
| `install_im` (~L240) | `sudo cp -R` build → `$INSTALL_DIR/<name>.app.new` → atomic swap (old → `USER_DIR/*.app.prev`) → **`sudo codesign -s - --force --deep --identifier "$IM_BUNDLE_ID"`** (fallback: non-sudo retry, second failure swallowed with `\|\| true`) → verifies only that `Identifier=` matches bundle ID. This exists because macOS 27 IMK rejects an endpoint whose signature Identifier ≠ bundle ID (issue #16, comment in code). |
| `install_prefs` (stable) | `sudo cp -R` → `/Applications/YabomishPrefs.app`. **No codesign at all** — linker adhoc (Identifier=`YabomishPrefs`) ships as-is. Dev variant builds an unsigned bash-launcher wrapper in `~/Applications`; nano skips prefs. |
| `rollback` | `mv .prev` back. No re-sign — preserves whatever signature `.prev` had (adhoc from its install). |
| `tools/all_platforms.sh:34` | Third adhoc site: `codesign -s -` after copying to `~/Library/Input Methods/` (legacy path, also copies a stale `.app` name — `build_im` now emits `.appbuild`). |

There is **zero** identity resolution in `yabomish.sh`: no `DEVELOPER_ID` read, no `security find-identity`, no entitlements.

### `tools/release.sh` (DMG/pkg release)

- **L7:** `: "${DEVELOPER_ID:=Developer ID Application: CHIH HSIAN LIN (2SYA986D7H)}"` — hardcoded personal default; env `DEVELOPER_ID=…` overrides. `:= ` treats explicit-empty as unset, so it *cannot* be emptied to disable. No existence/validity check anywhere.
- **`main()` order:** `build_im` → `build_prefs` → `create_installer` → `sign_apps` → `create_dmg` → (conditional `create_pkg`) → `notarize`.
- **`create_installer` (L363–376)** is where DMG contents actually get signed: copies staging apps into `build/安裝 Yabomish.app/Contents/Resources/`, then signs nested IM (`--identifier` = bundle ID, `--entitlements tools/YabomishIM.entitlements` — an **empty dict**, `--options runtime --timestamp`), nested Prefs (`com.yabomish.prefs`, matches `YabomishPrefs/Resources/Info.plist`), then the installer app itself (`com.yabomishim.inputmethod.YabomishInstaller`, runtime+timestamp), then `codesign --verify --deep --strict`.
- **`sign_apps` (L199–222)** re-signs the *staging* copies in `$IM_BUILD`/`YabomishPrefs.app` — redundant for the DMG (already copied), but load-bearing for the pkg path (`make_one_pkg` packages staging). Nano: `sign_apps nano` signs IM only.
- **`create_dmg`:** `cp -R` installer → staging → `hdiutil create/convert`. **No DMG signing, no re-sign.** Byte copy preserves embedded signatures.
- **DMG install path (runtime):** `安裝 Yabomish.app/Contents/MacOS/install` (bash heredoc in `create_installer`) → `osascript … with administrator privileges` → `Resources/root_install.sh` (confirmed in built artifacts `build/安裝 Yabomish.app/…` and `build/安裝 Yabomish nano.app/…`, plus helper `build/install_both.sh`): `killall`, `rm -rf` dest, `cp -R` embedded app → `/Library/Input Methods/` (IM) / `/Applications/` (Prefs), `chmod -R a+rX`. **No codesign. Signature preserved byte-for-byte.** Pkg `postinstall` likewise never re-signs.
- **Empty/bogus `DEVELOPER_ID`:** no silent adhoc fallback — `codesign` fails → `set -e` aborts mid-`create_installer`. Silent fallbacks exist only at the edges: pkg signing skipped-with-warning if no *Developer ID Installer* cert (L580–592, plus `WITH_PKG=1` forces unsigned pkg), and `notarize()` returns 0 with an info message if no notary credentials (L631–644).

## 2. Root cause of adhoc-everywhere

1. **`yabomish.sh install_im` unconditionally re-signs adhoc** (`-s -`, L240–242) — it would clobber even a properly Developer-ID-signed binary copied into the build dir. In practice its own `swiftc` output was never signed, so nothing good existed to preserve.
2. **Prefs is never signed by `yabomish.sh` at all** — linker adhoc from `swiftc` is the final state.
3. **Two entry points, opposite policies:** `release.sh` (signed, preserved through DMG install) vs `yabomish.sh` (adhoc) — **last installer wins**. Any DMG-installed signed copy is destroyed the next time the user runs `./yabomish.sh install`/menu-3, and vice-versa `release.sh` on a machine lacking the hardcoded cert either aborts at signing or gets run with `DEVELOPER_ID=-`. Installed apps being adhoc today proves the `yabomish.sh` path ran last (or DMGs were built adhoc/elsewhere — see OQ-2).
4. Every `yabomish.sh` rebuild+install produces a **new cdhash** → any TCC grant / keychain ACL keyed to the signing requirement is invalidated each time → recurring disclosure prompts. (Whether adhoc-vs-self-signed specifically matters to TCC is OQ-1 — not asserted here.)

## 3. Fix design: one stable identity for both paths

**New file `tools/signing.sh`** (sourced by both scripts via `$ROOT/tools/signing.sh`; constant lives here only):

```bash
YABOMISH_LOCAL_SIGN_IDENTITY="Yabomish Local Signing"

# Sets SIGN_IDENTITY. Returns 1 if nothing usable found. Never falls back to "-".
resolve_sign_identity() {
    local want="${YABOMISH_SIGN_IDENTITY:-${DEVELOPER_ID:-}}" did
    if [ -n "$want" ] && security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$want\""; then
        SIGN_IDENTITY="$want"; return 0
    fi
    did=$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" | head -1 | sed 's/^.*"\(.*\)".*/\1/')
    [ -n "$did" ] && { SIGN_IDENTITY="$did"; return 0; }
    security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$YABOMISH_LOCAL_SIGN_IDENTITY\"" \
        && { SIGN_IDENTITY="$YABOMISH_LOCAL_SIGN_IDENTITY"; return 0; }
    return 1
}

# sign_app <app> <identifier> [entitlements]
# Developer ID → hardened runtime + timestamp (notarizable).
# Self-signed → plain (no Apple timestamp; cannot notarize anyway).
sign_app() {
    case "$SIGN_IDENTITY" in
        *"Developer ID Application"*)
            codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "$2" \
                ${3:+--entitlements "$3"} --options runtime --timestamp "$1" ;;
        *)
            codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "$2" \
                ${3:+--entitlements "$3"} "$1" ;;
    esac
}
```

**One-time self-signed cert** (only needed if no Developer ID cert exists — OQ-3). Keychain Access GUI: *Certificate Assistant → Create a Certificate…*, Name = `Yabomish Local Signing`, Identity Type = Self Signed Root, Certificate Type = **Code Signing**. Scripted equivalent:

```bash
openssl req -x509 -newkey rsa:2048 -keyout /tmp/yabomish-sign.key -out /tmp/yabomish-sign.crt \
  -days 3650 -nodes -subj "/CN=Yabomish Local Signing" -addext "extendedKeyUsage=codeSigning"
openssl pkcs12 -export -inkey /tmp/yabomish-sign.key -in /tmp/yabomish-sign.crt \
  -name "Yabomish Local Signing" -out /tmp/yabomish-sign.p12 -passout pass:CHANGE_ME
security import /tmp/yabomish-sign.p12 -k ~/Library/Keychains/login.keychain-db -P CHANGE_ME -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s ~/Library/Keychains/login.keychain-db -k <login_pw> "Yabomish Local Signing"
security find-identity -v -p codesigning | grep "Yabomish Local Signing"   # verify
rm -f /tmp/yabomish-sign.key /tmp/yabomish-sign.crt /tmp/yabomish-sign.p12
```

**Critical mechanics:** the identity lives in the *user's login keychain*, so signing must run **as the user, before the sudo copy** — `sudo codesign -s "<identity>"` as root cannot see it. Signatures survive `cp -R`, so: sign build artifact in place → sudo-copy → verify on destination (read-only `codesign -dvv`).

### Edit points

- **`yabomish.sh`:** source `tools/signing.sh` near top; call `resolve_sign_identity` in `install_im`/`install_prefs` (on failure: `err` with cert-creation instructions; explicit `YABOMISH_SIGN_IDENTITY=-` documented as the only adhoc escape hatch). In `install_im`, replace L240–242 sudo adhoc block with `sign_app "$IM_APP" "$IM_BUNDLE_ID"` **before** the `cp -R` (keep the post-copy `GOT_ID` verify, extend it to print `Authority`/`CDHash`). In `install_prefs` (stable branch), add `sign_app "$PREFS_APP" com.yabomish.prefs` before the sudo copy. Dev variant: same `sign_app` call (user-dir install makes this trivially correct). Nano inherits via `install_im`.
- **`tools/release.sh`:** delete L7 hardcoded default; source `tools/signing.sh`; resolve at start of `main()` — if unresolved, `err` (release builds must not silently adhoc). Replace the three `codesign … "$DEVELOPER_ID"` sites (L208, L214 in `sign_apps`; L363, L369, L374 in `create_installer`) with `sign_app … "$SIGN_IDENTITY"` (drop `--sign "$DEVELOPER_ID"`; keep entitlements/runtime logic inside the helper). Keep `DEVELOPER_ID` env as override input to the resolver (back-compat with existing muscle memory/`RELEASE-SOP.md`). Note: with a self-signed identity, DMGs build fine but **cannot be notarized** — `notarize()` already skips gracefully; add a warn when identity isn't Developer ID.
- **`tools/all_platforms.sh:34`:** replace `-s -` with the shared resolver + `sign_app`, or delete the legacy macos_install path outright (recommend delete — superseded by `yabomish.sh` CLI).

### Migration notes

- First install under the stable identity changes the signing requirement **once** → expect one final TCC disclosure prompt + possible keychain ACL re-prompts (esp. `AIKeychain.swift` items in Prefs — OQ-4). Thereafter cdhash churn stops because the signer no longer changes per build.
- Recommended clean cutover: uninstall adhoc build first (`yabomish.sh uninstall`), then install stable-signed. Bundle IDs unchanged → `USER_DIR` data, defaults suites, and corpus downloads all survive.
- `.prev` rollback copies remain adhoc-signed; rolling back reintroduces churn — acceptable, but note it in the install log line.
- Pkg signing (*Developer ID Installer*) is a separate cert and is untouched; it stays conditional as today.

## 4. Explicitly open questions (not guessed)

- **OQ-1 (→ research stream):** Does `codesign -s -` adhoc vs a stable self-signed cert actually change TCC `kTCCServiceListenEvent` grant persistence? Do not assume — verify empirically: build twice with the stable identity, confirm identical `CDHash` (`codesign -dvv … | grep CDHash`), reinstall, watch unified log for `TCCAccessLaunchDisclosurePromptIfNeeded` recurrence over a day. If prompts persist with a stable cdhash, the trigger is elsewhere (e.g. requirement string, binary churn from version stamps in `CFBundleVersion`, or a macOS 27 IM-specific re-prompt).
- **OQ-2:** What identity is actually inside the shipped DMGs (`Yabomish-0.4.14/0.4.15-*.dmg`)? Needs: mount DMG, `codesign -dvv` on `安裝 Yabomish.app/Contents/Resources/YabomishIM.app` + installer itself. Determines whether today's adhoc installs came from `yabomish.sh` clobbering good DMG installs or from adhoc-built DMGs.
- **OQ-3:** Does this machine have the hardcoded `Developer ID Application: CHIH HSIAN LIN (2SYA986D7H)` cert (and a *Developer ID Installer* cert)? Subagent had no exec tool — main agent must run `security find-identity -v -p codesigning`. If absent, `release.sh` as-is cannot complete a signing step on this machine, which itself explains adhoc DMGs if builds were forced through.
- **OQ-4:** Will existing login-keychain items (AI API keys via `AIKeychain.swift`, shared by IM+Prefs) re-prompt after the one-time identity migration? Depends on their access ACLs (`SecAccessControl` creation flags) — check `AIKeychain.swift` before migrating.

## 5. Compressed summary

`yabomish.sh` never signs at build, adhoc-re-signs the IM at install (`-s -`, ~L240) and never signs Prefs; `tools/release.sh` signs correctly with a hardcoded Developer ID (L7) inside `create_installer`/`sign_apps`, and its DMG installer (`root_install.sh`, no re-sign) preserves that signature — so adhoc-everywhere = `yabomish.sh` ran last, with per-build cdhash churn. Fix: shared `tools/signing.sh` resolver (env `DEVELOPER_ID`/`YABOMISH_SIGN_IDENTITY` → auto-discovered Developer ID → persistent self-signed `Yabomish Local Signing` cert created once), sign as user pre-copy in both scripts, no silent adhoc fallback, one expected re-prompt at migration. TCC adhoc-vs-selfsigned efficacy flagged as OQ-1 for empirical verification, not asserted.