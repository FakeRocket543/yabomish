import Init

/-!
# Yabomish pure-core specification (Lean 4)

Executable abstract specifications for three pure policies in the Swift
implementation:

* `YabomishIM/Sources/Shared/FullWidthInput.swift`
* `YabomishIM/Sources/Shared/ClipboardDeliveryPolicy.swift`
* `YabomishIM/Sources/Shared/CommaCommandRunner.swift` (`authorizedKeyAccount`)

These proofs verify the abstract rules. They are NOT a proof of the Swift
binary, AppKit/InputMethodKit behavior, filesystem, Keychain, or OS APIs.
Keep the models aligned with Swift via the property/differential tests in
`YabomishIM/Tests/test_properties.swift`.
-/

namespace YabomishSpec

/-! ## Full-width direct input -/

/-- ASCII digit code `v` → full-width digit code (U+FF10..U+FF19); others unchanged. -/
def fullWidthDigit (v : Nat) : Nat :=
  if v ≤ 9 then 0xFF10 + v else v

theorem fullWidthDigit_range {v : Nat} (h : v ≤ 9) :
    0xFF10 ≤ fullWidthDigit v ∧ fullWidthDigit v ≤ 0xFF19 := by
  simp [fullWidthDigit, h]
  omega

theorem fullWidthDigit_injective_on_ascii {a b : Nat} (ha : a ≤ 9) (hb : b ≤ 9)
    (h : fullWidthDigit a = fullWidthDigit b) : a = b := by
  simp [fullWidthDigit, ha, hb] at h
  omega

/-- ASCII code → full-width letter code (U+FF21..U+FF3A uppercase,
U+FF41..U+FF5A lowercase); non-ASCII letters are unchanged. -/
def fullWidthLetter (v : Nat) (upper : Bool) : Nat :=
  if 65 ≤ v ∧ v ≤ 90 then 0xFF21 + (v - 65)
  else if 97 ≤ v ∧ v ≤ 122 then
    if upper then 0xFF21 + (v - 97) else 0xFF41 + (v - 97)
  else v

theorem fullWidthLetter_upper_range {v : Nat} (h65 : 65 ≤ v) (h90 : v ≤ 90) :
    0xFF21 ≤ fullWidthLetter v false ∧ fullWidthLetter v false ≤ 0xFF3A := by
  have h : 65 ≤ v ∧ v ≤ 90 := ⟨h65, h90⟩
  simp [fullWidthLetter, h]
  omega

theorem fullWidthLetter_lower_range {v : Nat} (h97 : 97 ≤ v) (h122 : v ≤ 122) :
    0xFF41 ≤ fullWidthLetter v false ∧ fullWidthLetter v false ≤ 0xFF5A := by
  have h90 : ¬ (65 ≤ v ∧ v ≤ 90) := by omega
  have h : 97 ≤ v ∧ v ≤ 122 := ⟨h97, h122⟩
  simp [fullWidthLetter, h90, h]
  omega

theorem fullWidthLetter_nonletter {v : Nat}
    (h1 : ¬ (65 ≤ v ∧ v ≤ 90)) (h2 : ¬ (97 ≤ v ∧ v ≤ 122)) :
    fullWidthLetter v false = v := by
  simp [fullWidthLetter, h1, h2]

/-! ## Clipboard delivery policy -/

inductive Reason where
  | clipboardChanged
  | focusChanged
  | composing
  | selectionChanged
  | longText
  | slow
  deriving DecidableEq

inductive Decision where
  | autoPaste
  | clipboardOnly (reason : Reason)
  deriving DecidableEq

/-- Mirrors `ClipboardDeliveryPolicy.decide` with Nat length/elapsed (seconds × 1). -/
def decide (sourceLength elapsed : Nat)
    (clipboardUnchanged focusUnchanged composing selectionUnchanged : Bool) : Decision :=
  if !clipboardUnchanged then .clipboardOnly .clipboardChanged
  else if !focusUnchanged then .clipboardOnly .focusChanged
  else if composing then .clipboardOnly .composing
  else if !selectionUnchanged then .clipboardOnly .selectionChanged
  else if sourceLength > 200 then .clipboardOnly .longText
  else if elapsed > 1 then .clipboardOnly .slow
  else .autoPaste

theorem decide_clipboardChanged_priority (len elapsed : Nat)
    (focus comp sel : Bool) :
    decide len elapsed false focus comp sel = .clipboardOnly .clipboardChanged := by
  simp [decide]

theorem decide_autoPaste_iff (len elapsed : Nat) (clip focus comp sel : Bool) :
    decide len elapsed clip focus comp sel = .autoPaste ↔
      clip = true ∧ focus = true ∧ comp = false ∧ sel = true ∧
      len ≤ 200 ∧ elapsed ≤ 1 := by
  unfold decide
  cases clip <;> cases focus <;> cases comp <;> cases sel <;> simp
  by_cases hL : 200 < len <;> by_cases hE : 1 < elapsed <;>
    simp [hL, hE] <;> omega

/-! ## API Keychain account binding -/

structure Endpoint where
  name : String
  baseURL : String
  deriving DecidableEq

inductive Account where
  | default
  | endpoint (name : String)
  | arbitrary (raw : String)
  deriving DecidableEq

def lookupEndpoint (name : String) : List Endpoint → Option Endpoint
  | [] => none
  | ep :: rest => if ep.name = name then some ep else lookupEndpoint name rest

/-- Abstract form of `CommaCommandRunner.authorizedKeyAccount`:
`target` and `global` are already normalized URLs. -/
def authorize (acct : Account) (target global : String) (eps : List Endpoint) : Option Account :=
  match acct with
  | .default => if target = global then some .default else none
  | .endpoint name =>
      match lookupEndpoint name eps with
      | none => none
      | some ep => if target = ep.baseURL then some (.endpoint name) else none
  | .arbitrary _ => none

theorem authorize_arbitrary (raw target global : String) (eps : List Endpoint) :
    authorize (.arbitrary raw) target global eps = none := rfl

theorem authorize_default_sound (target global : String) (eps : List Endpoint)
    (h : authorize .default target global eps = some .default) : target = global := by
  simp only [authorize] at h
  split at h
  · assumption
  · simp at h

theorem authorize_endpoint_sound (name target global : String) (eps : List Endpoint)
    (h : authorize (.endpoint name) target global eps = some (.endpoint name)) :
    ∃ ep, lookupEndpoint name eps = some ep ∧ ep.baseURL = target := by
  simp only [authorize] at h
  split at h
  · simp at h
  · rename_i ep hep
    split at h
    · rename_i hurl
      exact ⟨ep, hep, hurl.symm⟩
    · simp at h

theorem authorize_returns_default_or_endpoint (acct : Account) (target global : String)
    (eps : List Endpoint) (a : Account) (h : authorize acct target global eps = some a) :
    a = .default ∨ ∃ name, a = .endpoint name := by
  cases acct with
  | arbitrary raw => simp [authorize] at h
  | default =>
      simp only [authorize] at h
      split at h
      · simp at h
        exact Or.inl h.symm
      · simp at h
  | endpoint name =>
      simp only [authorize] at h
      split at h
      · simp at h
      · rename_i ep _
        split at h
        · simp at h
          exact Or.inr ⟨name, h.symm⟩
        · simp at h

end YabomishSpec
