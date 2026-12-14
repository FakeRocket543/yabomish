# macOS input-method TCC disclosure prompts — research brief

Machine investigated: `macOS 27.2.1 (26B131)`, this Mac, 2026-12-14.
App investigated: YabomishIM (`com.yabomishim.inputmethod.YabomishIM`, adhoc,
`/Library/Input Methods/YabomishIM.app`) + YabomishPrefs (`com.yabomish.prefs`).

Evidence tags used below: **[verified-local]** = observed on this machine
(unified log / TCC.db / binary strings, 2026-12-14); **[verified]** = Apple
documentation or source code; **[community]** = project/forum report;
**[speculation]** = inference, not proven.

---

## 0. TL;DR — the headline correction

**The recurring `#ManagedTCCDefaults showing the prompt` log line is not a
visible prompt, is not specific to input methods, and is not caused by
adhoc signing.** [verified-local]

On macOS 27 every GUI process launch (TextEdit, Chrome, BluetoothUIServer,
YabomishPrefs, YabomishIM — all of them) runs the same 3-step framework
sequence in ~5 ms:

```
msg .1  TCCAccessRequest, service=kTCCServiceListenEvent, preflight=yes, query=1
        → AUTHREQ_RESULT authValue=0, authReason=5      (not granted; NO dialog)
msg .2  TCCAccessLaunchDisclosurePromptIfNeeded          (user tccd)
        → log "#ManagedTCCDefaults showing the prompt for <bundle-id>"
        → system tccd: TCCAccessCheckIfDisclosurePromptIsNeeded → REPLY (0)
        → REPLY to app                                    (not needed; NO dialog)
```

* [verified-local] 11:44:12 launch of YabomishIM (pid 91162): the disclosure
  request at `11:44:12.190` is answered at `11:44:12.194` — 4 ms, including a
  sub-check that returned `0`. No human clicked anything.
* [verified-local] Same pattern, same day, for `com.google.chrome`,
  `com.google.chrome.for.testing`, `com.apple.TextEdit`,
  `com.apple.BluetoothUIServer`, `com.apple.quicklook.ui.helper`, Adobe
  ACCFinderSync, etc. — each logged "showing the prompt" and replied instantly.
* [verified-local] All 8 ListenEvent requests by YabomishIM/Nano/Prefs
  processes today (11:31–13:41) are `preflight=yes, query=1`. **Zero**
  non-preflight (real prompt) ListenEvent requests occurred today.
* [verified-local] `managed_overrides` table in the system TCC.db is **empty**
  on this machine; `profiles status -type enrollment` = not enrolled, no
  configuration profiles installed. There is no managed row pending
  disclosure for Yabomish — hence `CheckIfDisclosurePromptIsNeeded → 0`.

So there is nothing visible to "stop recurring" in these log lines, and
re-signing will not remove them (Apple-signed TextEdit produces them too).
What adhoc signing *does* break — real TCC grants evaporating every rebuild —
is a separate, also-verified problem (§3). Fix that for grant durability,
not to silence the disclosure log line.

If a user *does* see an actual dialog, it is a different event from
everything in today's log. Capture the timestamp + screenshot and re-check
with `preflight=` (§7).

---

## 1. What `TCCAccessLaunchDisclosurePromptIfNeeded` / `#ManagedTCCDefaults` is

### 1.1 Mechanism [verified-local + verified]

`TCCAccessLaunchDisclosurePromptIfNeeded` is an exported function of the
private `TCC.framework`, called by a system framework during GUI process
launch (the app binary itself does not import it — [verified-local]
`dyld_info -imports` on YabomishIM, YabomishPrefs and TextEdit shows no
`TCCAccessLaunchDisclosurePromptIfNeeded`, `IOHIDCheckAccess`,
`CGPreflightListenEventAccess` or `CGRequestListenEventAccess` import; the
exact in-process caller library could not be determined — [speculation]
AppKit/SkyLight/TCC dylib initializer).

It is handled by the **user** `tccd`, which logs
`#ManagedTCCDefaults showing the prompt for <id>` (logged *before* the
decision — hence the misleading wording), then asks the **system** `tccd`
via `TCCAccessCheckIfDisclosurePromptIsNeeded`. Only if a pending managed
disclosure exists does a UI appear; the result is then written to the
`managed_overrides` table (a new table in the macOS 27 TCC.db schema,
[verified-local] `.schema managed_overrides`, alongside the classic
`access` table), the disclosure-presented flag is set, and the user's
Allow/Not-Now choice is forwarded back (`-SetDisclosurePromptAcknowledged…`,
"Failed to update managed override with user choice…",
"Failed to re-query managed_overrides after disclosure prompt" —
strings in `/System/Library/PrivateFrameworks/TCC.framework/Support/tccd`,
[verified-local]).

`#ManagedTCCDefaults` is the macOS 27 implementation of **managed TCC
defaults**: permission defaults declared for an app by device management —
either migrated PPPC profile rows or the new Declarative Device Management
(DDM) `com.apple.configuration.app.settings` → `Privacy` →
`PermissionDefaults` declaration, read via `ManagedSettingsObjC` /
`MOEffectiveSettingsStore` (weak-imported by tccd [verified-local]).
On first launch after such a declaration lands, the user gets **one
consolidated consent prompt** (org name + justification + permissions)
instead of separate per-service prompts:

* Apple/DDM schema and seven-service list (Accessibility, Bluetooth,
  Camera, Dictation, Local Network, Location, Microphone — **Input
  Monitoring / ListenEvent is not in the DDM list image; ListenEvent stays
  in legacy PPPC, deny/user-only, never silently granted**):
  https://mdm.tools/blog/pppc-macos-27-still-needs-a-profile/
* Jamf's deployment guide (Allow → defaults applied, not prompted again;
  Not Now → normal per-permission prompts later; AppKit-based apps only;
  user channel; supervised + MDM-enabled user required):
  https://support.jamf.com/en/articles/16923001-deploying-app-privacy-permission-defaults-in-macos-27
* Tested end-to-end behaviour, incl. "prompt only lists permissions the
  user hasn't already been asked about":
  https://www.ssmacadmin.com/posts/2026-09-30-macos27-intune-privacy-and-binary-control/
* WWDC26 announcement walkthrough with screenshots of the consolidated
  dialog:
  https://philipross.github.io/posts/DDM-App-Privacy/

### 1.2 Which macOS version introduced it?

**macOS 27 (Golden Gate).** [community + verified-local]

* The KeyPath project, testing a fresh install on the macOS 27.0 beta
  (2026-07-02), noted: "a new `TCCAccessLaunchDisclosurePromptIfNeeded` IPC
  appears", together with the disappearance of the per-user
  `~/Library/Application Support/com.apple.TCC/` directory (also
  [verified-local]: that path does not exist on this 27.2.1 machine; only
  the system `/Library/Application Support/com.apple.TCC/TCC.db` exists):
  https://github.com/malpern/KeyPath/issues/931
* No evidence of this IPC/function exists for macOS 26 in any source
  searched; the feature ships as part of macOS 27's DDM App Privacy /
  managed-TCC migration (see §1.1 sources above).

### 1.3 Is it the "input monitoring" prompt users talk about?

**No — three different things are being conflated**, all visible in the
same launch window [verified-local]:

| Thing | TCC service / RPC | Visible UI? | Trigger |
|---|---|---|---|
| Launch disclosure check | `TCCAccessLaunchDisclosurePromptIfNeeded` → `TCCAccessCheckIfDisclosurePromptIsNeeded` | Only if a managed (MDM/DDM/PPPC-migrated) default is pending | Every GUI launch, all apps |
| ListenEvent **preflight** | `TCCAccessRequest`, `kTCCServiceListenEvent`, `preflight=yes` (≈ `IOHIDCheckAccess` / `CGPreflightListenEventAccess`) | Never | Framework launch plumbing; also WindowServer checks the accessor twice |
| ListenEvent **request** | `TCCAccessRequest`, `preflight=no` (≈ `IOHIDRequestAccess` / `CGRequestListenEventAccess`) | Yes: alert + entry added to Settings → Input Monitoring, switched off | Only when app code asks |

Input Monitoring itself (the ListenEvent grant) was split out of
Accessibility in macOS Catalina (10.15); it authorises *listening* to
keyboard/mouse/trackpad events system-wide, while Accessibility authorises
*acting* (post/modify events) and already includes listening:
https://www.lets-suite.com/blog/input-monitoring-mac ,
https://developer.apple.com/documentation/iokit/3181574-iohidrequestaccess ,
https://developer.apple.com/documentation/iokit/3181573-iohidcheckaccess

YabomishIM has **never** had a ListenEvent row and has **never** issued a
real (non-preflight) request [verified-local]: querying the system TCC.db
shows rows only for `kTCCServicePostEvent`, `kTCCServiceAccessibility`,
`kTCCServiceScreenCapture` (auth_value=2 = allowed; auth_value mapping
0 denied / 1 unknown / 2 allowed / 3 limited:
https://www.tccparser.com/en/blog/tcc-access-table-schema-versions ).
That is expected: an InputMethodKit input method receives keystrokes via
Text Services/WindowServer for the focused client app; it does not need to
tap/listen to HID events at all.

---

## 2. Why does it recur? Hypothesis testing

### (a) "Adhoc cdhash changes every rebuild → TCC treats each build as new"

**True for real grants; false as an explanation of the disclosure log
lines.** [verified]

* [verified] Apple TN3127: "macOS solves this problem by recording your
  app's DR [designated requirement] in its database… Each time your app
  tries to access the microphone, macOS checks that this version of the
  app satisfies the original DR." And: "Unsigned code has no DR. **Ad hoc
  signed code… has a DR but it's tied to that specific version of the
  code.** In both cases macOS can't reliably track the identity of the
  code… If you tweak the code and run it again, macOS repeats that
  prompt."
  https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements
* [verified-local] Yabomish's installed adhoc DR is literally per-build:
  `codesign -d -r -` → `designated => cdhash H"03742b6b…"` and
  `yabomish.sh:240` signs with `codesign -s - --force --deep --identifier …`.
  Every rebuild = new cdhash = old DR unsatisfied.
* [community, measured] The loom project measured exactly this in
  production: "every rebuild/self-update roll… produces a new cdhash — so
  any TCC grant made to the previous build silently evaporates and the
  operator is re-prompted":
  https://github.com/rjwalters/loom/blob/main/defaults/docs/macos-tcc-codesign.md ,
  https://github.com/rjwalters/loom/issues/6366
* [verified-local] A side-effect is visible in today's log at 12:22:19 for
  the long-running YabomishPrefs (pid 693): `cdhash mismatch:
  file:///Applications/YabomishPrefs.app/, {16973e9e…}, {c0502e04…}` +
  `Failed to copy signing info … #-67034` — i.e. the on-disk bundle was
  rebuilt while the process was running, and WindowServer's identity copy
  no longer matched. Harmless here, but it is the adhoc instability made
  visible.

But the disclosure check (§0) fires for TextEdit/Chrome too, replies
"not needed" in ~1 ms, and has no managed row to match against — signing
cannot affect it. **(a) explains re-prompting for real grants, not the
log recurrence.**

### (b) "macOS re-discloses periodically for unsigned input methods regardless"

**Refuted for the disclosure mechanism.** [verified-local] The new
`managed_overrides` schema has a `one_time_reprompt_eligible` column and
tccd strings such as "ignoring None … disclosure already presented,
record preserved" — disclosure is designed as one-time per managed
record, acknowledged once. On this machine there are zero managed rows
and the check returns 0 every time; there is no periodic timer involved.
The recurrence frequency today (11:31, 11:44, 11:46, 12:33×2, 13:40,
13:41…) matches exactly the frequency of **Yabomish process launches**
(each new pid: 90316, 91162, 91345, 22312, 22332, 32530, 32604), not a
timer. [verified-local]

### (c) "Every IME process relaunch re-triggers if not stable-signed"

**Half-true, and the false half matters.** The *checks* (preflight +
disclosure) re-run on every relaunch of **every** GUI app, signed or not
— that part is unconditional launch plumbing (§6). What stable signing
changes is only whether a *real grant* (Accessibility, PostEvent,
ListenEvent if ever requested) survives to the next launch. An IME
relaunch with a stable-signed binary produces the same two log lines
with the same instant `REPLY (0)`; [verified-local] Apple-signed
TextEdit/Chrome prove the point by counterexample.

Input-method projects corroborate that nobody "eliminated" these checks —
they eliminated *grant evaporation* by signing properly, and never
requested ListenEvent in the first place (§3).

---

## 3. Does stable signing (self-signed cert / Developer ID) make it prompt only once?

**For real TCC grants: yes.** [verified + community]
**For the disclosure log lines: no, nothing does.** [verified-local]

* [verified] TN3127's default DR for certificate-signed code is
  `identifier "<bundle-id>"` **and** a certificate-chain requirement
  (Developer ID: `anchor apple generic and identifier … and certificate
  leaf[subject.OU] = <TeamID> …`). Two builds satisfy each other's DR iff
  identifier + signing team match — the cdhash does not enter into it.
  The technote's design goal is exactly "a privilege acquired by an
  existing version is still available to a new version":
  https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements
* [community, documented + measured on a real host] A reused **self-signed**
  code-signing certificate gives a certificate-anchored DR
  (`identifier "X" and certificate leaf = H"…"`) that "survives a
  rebuild — the identity, not the per-build hash, is what's pinned";
  unset identity falls back to adhoc and grants reset per rebuild. The
  writeup includes the full one-time setup (Certificate Assistant or
  openssl + `security import … -T /usr/bin/codesign`) and the caveat that
  a self-signed identity is per-host/per-keychain:
  https://github.com/rjwalters/loom/blob/main/defaults/docs/macos-tcc-codesign.md
* [community] Same conclusion from an Apple-sourced research memo
  (ad-hoc → Developer ID transition): first Developer-ID build is new
  code to TCC (one re-grant), thereafter identifier+TeamID keeps the DR
  stable; switching a stale row off/on is not documented to rebind it —
  remove the stale Settings row and add the current app:
  https://github.com/hadrysm/foldwise-voice/blob/main/docs/research/macos-tcc-signing-identity-transition.md
* [community] Keyameleon (a global-shortcut app that *does* need
  ListenEvent) documents the failure mode and fix from the other side:
  a row "saved for a different signature, for example after reinstalling
  a differently signed build, shows the switch on while the new process
  reads denied"; their recovery is `tccutil reset ListenEvent <own
  bundle-id>` + re-request, with separate debug/release bundle IDs so
  dev builds never clear the release row:
  https://github.com/mastro993/keyameleon/blob/main/docs/choices/input-monitoring-permission.md
* [verified] **Notarization itself is irrelevant to TCC identity** — it is
  a Gatekeeper assessment; what pins the DR is the signing certificate/
  team. (Notarization still matters for first-launch Gatekeeper UX on
  other people's Macs.)

How the comparable input-method projects ship:

* **vChewing** — optional `--sign [TEAM_ID]` release path (default Team
  `WEY3MS268C`): Developer-ID signs the app, builds the pkg, notarises
  and staples; also ships an unsigned variant. Entitlements: sandbox +
  network.client + user-selected.read-write. No ListenEvent request
  anywhere — IMK needs none.
  https://github.com/vChewing/vChewing-macOS/blob/main/BuildPKG.sh
* **Squirrel (Rime)** — `DEV_ID` env var enables codesign + notarisation
  ("Apple Developer ID needed", Developer ID Installer cert required for
  the distribution pkg); local `make install` without it is explicitly
  "not very recommended".
  https://github.com/rime/squirrel/blob/master/INSTALL.md
* **Karabiner-Elements** — not an IME but the canonical counterexample:
  it *does* listen globally, and since v16 relies on **Accessibility**
  alone ("granting Accessibility also provides the permission needed to
  capture input events from physical devices"; separate Input Monitoring
  needed only ≤15.9). Its grant durability comes from Developer-ID
  signing/notarisation of all components, not from any plist trick:
  https://karabiner-elements.pqrs.org/docs/manual/misc/required-macos-settings/

**Expect exactly one re-grant after switching signing identity** (old
rows are bound to the old cdhash DR), then stability — provided bundle
id + the same certificate/team are reused and the install path stays
stable (`/Library/Input Methods/…`).

---

## 4. Is there a plist key / entitlement / API that suppresses it?

**No suppression mechanism exists for the launch-disclosure check or the
ListenEvent preflight.** [verified] **No Apple usage-description key for
Input Monitoring exists.** [verified]

* [verified] Apple's official "Protected resources" index lists every
  `*UsageDescription` key (Bluetooth, Camera, Microphone, Photos,
  Location, Files & Folders, …, Speech, Siri — full list read to the end).
  There is **no** `NSInputMonitoringUsageDescription`:
  https://developer.apple.com/documentation/bundleresources/protected-resources
* [verified-local] The same negative result from three independent local
  sources: (i) no match in the macOS SDK headers/frameworks
  (`xcrun --show-sdk-path`), (ii) no match in tccd's own strings, while
  tccd *does* contain 41 other `NS*UsageDescription` literals it looks
  up (…`NSHomeKitUsageDescription`, then directly
  `NSMicrophoneUsageDescription` — the alphabetical slot where an
  InputMonitoring key would sit is empty), (iii) no
  `developer.apple.com` documentation page for the key name.
* [community, uncorroborated] One project (keyameleon, cited in §3)
  asserts "`Info.plist` must include `NSInputMonitoringUsageDescription`;
  without it, `IOHIDRequestAccess` fails silently with no prompt." Given
  the three negative results above, treat this as **unproven** — at best
  a harmless no-op key. Do not add it expecting any effect; and note it
  could never *suppress* a prompt, only (allegedly) enable one.
  https://github.com/mastro993/keyameleon/blob/main/docs/choices/input-monitoring-permission.md
* [verified] `TSInputMethod*` keys (`ComponentInputModeDict`,
  `InputMethodConnectionName`, `tsInputMethodCharacterRepertoireKey`, … —
  all present in YabomishIM's plist) are pure registration metadata for
  Text Input Source selection; no TCC semantics:
  https://developer.apple.com/documentation/inputmethodkit/ ,
  YabomishIM/Resources/Info.plist (local).
* [verified] There is no entitlement that pre-grants or suppresses
  ListenEvent. The only programmatic paths are `IOHIDCheckAccess`
  (preflight, never prompts) and `IOHIDRequestAccess` /
  `CGRequestListenEventAccess` (may prompt) — macOS 10.15+:
  https://developer.apple.com/documentation/iokit/3181573-iohidcheckaccess ,
  https://developer.apple.com/documentation/iokit/3181574-iohidrequestaccess
  The only silent-grant path is an MDM PPPC `ListenEvent` policy — and
  even that only *allows*; it cannot hide the disclosure check of §1.
  https://www.ssmacadmin.com/posts/2026-09-30-macos27-intune-privacy-and-binary-control/
* [verified-local] Yabomish already follows the only real
  "suppression" pattern: **never ask**. No `CGEventTap`, no global/local
  event monitors, no `IOHID*` access calls in shipped code (the sole
  `addLocalMonitorForEvents` hit is in `tools/e2e_live/main.swift`, a
  test harness). IMK keystroke delivery does not require ListenEvent.

---

## 5. What does the prompt UI look like on macOS 26/27?

Two different UIs exist; **neither appeared on this machine today**
[verified-local, §0]. If the user reports seeing one, it is not the
mechanism in today's log.

**(i) Launch-disclosure (managed defaults, macOS 27)** [verified + community]

A single consolidated **dialog** (not a notification) on first launch
after the declaration arrives: organisation name, the admin's
justification text, and the list of not-yet-decided permissions, with
**Allow as the default/highlighted button** and **Not Now** as the
alternative (Jamf guide + mdm.tools summary + screenshots in the
Philip Ross walkthrough linked in §1.1). Allow → defaults applied,
user "not prompted again for the services". Not Now → acknowledgement
is recorded (disclosure won't re-show for that record) but no grants
are applied; the app falls back to ordinary per-service prompts when
it actually needs something. There is no "don't ask again" checkbox —
the one-time acknowledgement *is* the persistence. (Separate case:
legacy PPPC-granted **Accessibility** now additionally shows a
non-blocking Notification Center banner and is user-revocable —
https://philipross.github.io/posts/DDM-App-Privacy/ .)

**(ii) Classic Input Monitoring request** [community]

`IOHIDRequestAccess` shows a system alert and adds the app to
Privacy & Security → Input Monitoring **switched off**; the user must
toggle it there, and the grant applies only to processes started
afterwards ("Quit & Reopen"). Dismissing/denying persists as a denied
row for that code identity — it re-asks only after `tccutil reset`,
row removal, or an identity (signature) change:
https://github.com/mastro993/keyameleon/blob/main/docs/choices/input-monitoring-permission.md ,
https://support.apple.com/guide/mac-help/control-access-to-input-monitoring-on-mac-mchl4cedafb6/mac

---

## 6. Why does a plain SwiftUI prefs app trigger ListenEvent preflights?

**Normal framework noise; nothing in app startup is required.** [verified-local]

* [verified-local] YabomishPrefs (pid 32609, cold launch 13:41:13)
  reproduces the identical triple sequence as the IME and as Apple
  TextEdit/Chrome: self ListenEvent preflight (msg .1) → two WindowServer
  preflights for the accessor → disclosure check (msg .2, reply 0).
  Earlier a long-running prefs process (pid 693) also drew WindowServer
  ListenEvent checks at 12:22:19 and 12:31:36 (the 12:22 one with the
  cdhash-mismatch note of §2a).
* [verified-local] Neither prefs nor IME binaries import the relevant
  symbols (`dyld_info -imports`); the calls originate in linked system
  frameworks during launch/connection setup, not in app code. The same
  is true for TextEdit — an Apple-signed app with no input-monitoring
  feature. WindowServer preflights any client process it creates a
  session/connection for, because it must decide whether that process
  may receive/listen to input-related events.
* [speculation, labelled] Which exact initializer issues msg .1/.2
  (AppKit vs SkyLight vs TCC dylib constructor) could not be pinned down
  from available symbols; it does not affect any conclusion — no app-code
  change can stop framework launch checks, and they are non-prompting
  (`preflight=yes`) by construction.

(Related but separate: at 13:41:14 prefs also issued an Accessibility
preflight — `kTCCServiceAccessibility, preflight=yes` — consistent with
framework-layer trusted-client checks; also non-prompting.)

---

## 7. Recommendations, ranked

1. **Do nothing about the log lines; document them as macOS 27 launch
   noise.** They are per-launch, ~5 ms, reply-not-needed, present for
   every GUI app including Apple's own. Any log-monitoring/alerting
   should filter on `function=TCCAccessLaunchDisclosurePromptIfNeeded`
   + `preflight=yes` as benign. Signing changes, plist keys and
   entitlements will not remove them. [verified-local]
2. **Keep never-requesting ListenEvent.** Do not add
   `IOHIDRequestAccess` / `CGRequestListenEventAccess` / listen-only
   `CGEventTap` to the IME or prefs — that is the *only* way a real
   Input Monitoring prompt + Settings row comes into existence.
   IMK delivery needs no such grant. If a future feature truly needs
   global listening, note Accessibility already covers listen-only taps
   (Karabiner ≥16, WWDC19) — prefer that single grant over adding
   ListenEvent. [verified]
3. **Adopt a stable signing identity anyway — for grant durability, not
   log silence.** Reused self-signed code-signing cert (free, per-host;
   loom's documented setup) or Developer ID (needed for notarised
   distribution; vChewing/Squirrel both do this). This makes the
   existing Accessibility/PostEvent grants survive rebuilds instead of
   evaporating per cdhash, and removes cdhash-mismatch identity noise
   (§2a). Budget for **one** re-grant after the switch and instruct
   users to remove stale Settings rows rather than toggling them.
   [verified + community]
4. **Keep bundle IDs and install paths stable; separate dev identity.**
   Dev builds should use a distinct bundle id (keyameleon ADR-0008
   pattern) so `tccutil reset`/row churn in development never touches
   the release rows; keep shipping from the same
   `/Library/Input Methods/…` path. [community]
5. **Do not add `NSInputMonitoringUsageDescription` or any
   "suppression" entitlement.** No evidence any system component reads
   such a key (§4); adding it only creates a false sense of mitigation.
   [verified]
6. **If a visible dialog is ever actually seen**, capture timestamp +
   screenshot and correlate: `log show --last 1h --predicate
   'process == "tccd"'` looking for `preflight=no` or a disclosure
   `REPLY` taking seconds (human click) rather than milliseconds.
   On 2026-12-14 no such event exists in the log. [verified-local]

### Explicitly unanswered / not determinable

* The exact framework call site of msg .1/.2 inside a GUI launch
  (symbols not exported to the app binary). Doesn't affect remediation.
* Whether `TCCAccessLaunchDisclosurePromptIfNeeded` exists in macOS 26 —
  no evidence found either way; the only report calls it new in the
  macOS 27 beta. [community]
* Whether `NSInputMonitoringUsageDescription` has any effect anywhere —
  claimed by one project, contradicted by Apple's docs index, the SDK,
  and tccd's own string table. [verified negative; claim unproven]
* Whether ListenEvent can ever be a *managed* (disclosure-prompt)
  service: the macOS 27 DDM App Privacy list (§1.1) excludes it, so on
  current evidence the launch-disclosure UI is never about ListenEvent
  specifically. [verified from schema summaries; Apple schema itself is
  the authority]

---

## Sources

Apple (primary):
- TN3127 Inside Code Signing: Requirements —
  https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements
- IOHIDRequestAccess / IOHIDCheckAccess —
  https://developer.apple.com/documentation/iokit/3181574-iohidrequestaccess ,
  https://developer.apple.com/documentation/iokit/3181573-iohidcheckaccess
- Protected resources (usage-description key index) —
  https://developer.apple.com/documentation/bundleresources/protected-resources
- InputMethodKit — https://developer.apple.com/documentation/inputmethodkit
- Control access to input monitoring (Mac User Guide, macOS 27) —
  https://support.apple.com/guide/mac-help/control-access-to-input-monitoring-on-mac-mchl4cedafb6/mac

Local machine (2026-12-14, macOS 27.2.1): unified log (`tccd`, pids
90316/91162/91345/22312/22332/32530/32604/32609 et al.), system TCC.db
(`.schema`, `access`/`managed_overrides` queries),
`strings` on `TCC.framework/Support/tccd`, `codesign -dvv` /
`codesign -d -r -` on YabomishIM.app, `dyld_info -imports`,
`profiles status -type enrollment`.

MDM / macOS 27 disclosure mechanism:
- https://mdm.tools/blog/pppc-macos-27-still-needs-a-profile/
- https://support.jamf.com/en/articles/16923001-deploying-app-privacy-permission-defaults-in-macos-27
- https://www.ssmacadmin.com/posts/2026-09-30-macos27-intune-privacy-and-binary-control/
- https://philipross.github.io/posts/DDM-App-Privacy/
- https://github.com/malpern/KeyPath/issues/931 (macOS 27 beta: new IPC)

Signing-identity durability (community, measured):
- https://github.com/rjwalters/loom/blob/main/defaults/docs/macos-tcc-codesign.md
- https://github.com/rjwalters/loom/issues/6366
- https://github.com/hadrysm/foldwise-voice/blob/main/docs/research/macos-tcc-signing-identity-transition.md
- https://github.com/mastro993/keyameleon/blob/main/docs/choices/input-monitoring-permission.md

Input-method / keyboard projects:
- https://github.com/vChewing/vChewing-macOS/blob/main/BuildPKG.sh
- https://github.com/rime/squirrel/blob/master/INSTALL.md
- https://karabiner-elements.pqrs.org/docs/manual/misc/required-macos-settings/

TCC database semantics:
- https://www.tccparser.com/en/blog/tcc-access-table-schema-versions
- https://www.lets-suite.com/blog/input-monitoring-mac
