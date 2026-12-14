# DR signing-stability proof — E2E run (2026-12-14)

Verdict: **FAIL (in this agent environment)** — the freshly built bundle is NOT
identically designated to the installed one, because this build silently fell
back to ad-hoc signing. The stable-signing mechanism itself is proven on a
scratch copy (below): with a successful Developer ID signing, the DR is
byte-identical to the installed DR. Root cause is TSA reachability, not the
identity/keychain.

Nothing was installed; the running/installed IM was not touched (installed DR
re-checked unchanged at the end).

## 1. Installed DR (before rebuild)

`~/Library/Input Methods/YabomishDev.app` (`codesign -d -r-`):

```
designated => identifier "com.yabomishim.inputmethod.YabomishIMDev" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = "2SYA986D7H"
```

dv: `Identifier=com.yabomishim.inputmethod.YabomishIMDev`,
`TeamIdentifier=2SYA986D7H`, `flags=0x0(none)`, Timestamp=Dec 14, 2026 18:25:44.

## 2. Rebuild

`YABOMISH_DEV=1 ./yabomish.sh build` — exit 0, but both apps logged:

```
[!!] 正式簽章失敗（憑證私鑰取用問題？），本輪退回 ad-hoc
[OK] YabomishDev.app [full] (build 20261214.1829.9b6ac48, 109M)
[!!] 正式簽章失敗（憑證私鑰取用問題？），本輪退回 ad-hoc
[OK] YabomishPrefs.app
```

## 3. Freshly built bundle — DR comparison

`YabomishIM/build/YabomishDev.appbuild` (`codesign -d -r-`):

```
# designated => cdhash H"4c7f2fb6660c96abaff4e1b7a00bfc1ba2db6c0d"
```

dv: `Identifier=com.yabomishim.inputmethod.YabomishIMDev` ✓,
`TeamIdentifier=not set` ✗ (expected `2SYA986D7H`),
`Signature=adhoc`, `flags=0x2(adhoc)`.

**Identical DR: NO** — installed is the stable cert/identifier requirement;
fresh build is an ad-hoc `cdhash` requirement, which changes every rebuild.
Acceptance criteria (TeamIdentifier=2SYA986D7H) not met by the built artifact.

`codesign --verify --deep --strict YabomishIM/build/YabomishDev.appbuild`
→ **exit 0** (as expected, adhoc also verifies clean).

## 4. Adhoc contrast (scratch copy in /tmp, `codesign -s - --force --deep`)

```
# designated => cdhash H"4c7f2fb6660c96abaff4e1b7a00bfc1ba2db6c0d"
```

`TeamIdentifier=not set`, `Signature=adhoc`. The `cdhash` is the unstable part:
it is derived from the code-directory hashes, so any binary change changes the
DR and TCC/keychain grants keyed to it do not survive.

## 5. Root-cause diagnosis (scratch copies only, nothing installed)

- `security find-identity -v -p codesigning` → 2 valid identities, including
  `Developer ID Application: CHIH HSIAN LIN (2SYA986D7H)` — identity exists.
- Replaying the script's exact signing command on a scratch copy
  (`codesign -s "Developer ID Application: … (2SYA986D7H)" --force --deep
  --identifier com.yabomishim.inputmethod.YabomishIMDev`) fails deterministically
  (tried twice):

  ```
  A timestamp was expected but was not found.   (exit 1)
  ```

- `curl -m 10 https://timestamp.apple.com/tsa` → timeout (curl 28, http 000):
  Apple TSA is unreachable from this agent environment. Default Developer ID
  signing requests a secure timestamp; with the TSA unreachable it fails, and
  `yabomish.sh` `sign_app()` (stderr to /dev/null) falls back to ad-hoc.
  The installed build's 18:25 timestamp shows TSA was reachable in whatever
  context built that one — this is environment/network, not keychain ACL
  (the script's guessed message "憑證私鑰取用問題？" is wrong here).

- **Positive control:** same scratch copy signed with `--timestamp=none`
  succeeds (exit 0), `TeamIdentifier=2SYA986D7H`, verify exit 0, and DR is
  **byte-identical to the installed DR**:

  ```
  designated => identifier "com.yabomishim.inputmethod.YabomishIMDev" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = "2SYA986D7H"
  ```

## Conclusion

- Stable DR across rebuilds: **mechanism proven** (positive control above),
  **E2E via `yabomish.sh build` in this environment: failed** — TSA unreachable
  → Developer ID signing fails → silent adhoc fallback → cdhash DR.
- Fix options for the owner (not applied, read-only task): add
  `--timestamp=none` to `sign_app()` in `yabomish.sh` (local dev builds don't
  need a secure timestamp; notarization is not involved), and/or stop hiding
  codesign stderr so the real error surfaces. With `--timestamp=none` this
  exact build would have produced the installed DR verbatim.
- Caveat: the `cdhash` values in §3/§4 coincided because re-signing the same
  unchanged binary adhoc reproduces the same code directory; they still differ
  across real code changes, unlike the cert-based DR.
