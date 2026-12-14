import Std
namespace RhoDyn

inductive TraceCall where
  | added | baseline | aligned | abstain
  deriving DecidableEq, Repr

def traceCall (width limit : Nat) (residence comparator : Bool) : TraceCall :=
  if width > limit then .abstain
  else if residence = comparator then .aligned
  else if residence then .added
  else .baseline

theorem trace_abstain_iff (width limit : Nat) (residence comparator : Bool) :
    traceCall width limit residence comparator = .abstain ↔ width > limit := by
  cases residence <;> cases comparator <;> simp [traceCall]

theorem trace_alignment_iff (width limit : Nat) (residence comparator : Bool) :
    traceCall width limit residence comparator = .aligned ↔ width ≤ limit ∧ residence = comparator := by
  by_cases h : limit < width <;> cases residence <;> cases comparator <;> simp [traceCall, h, Nat.not_lt.mp]

theorem trace_added_iff (width limit : Nat) (residence comparator : Bool) :
    traceCall width limit residence comparator = .added ↔
      width ≤ limit ∧ residence = true ∧ comparator = false := by
  by_cases h : limit < width <;> cases residence <;> cases comparator <;> simp [traceCall, h, Nat.not_lt.mp]

theorem trace_baseline_iff (width limit : Nat) (residence comparator : Bool) :
    traceCall width limit residence comparator = .baseline ↔
      width ≤ limit ∧ residence = false ∧ comparator = true := by
  by_cases h : limit < width <;> cases residence <;> cases comparator <;> simp [traceCall, h, Nat.not_lt.mp]

/-- The proxy branch that tests amplitude has priority. -/
def proxyCall (amplitude residence : Bool) : TraceCall :=
  if amplitude then .baseline else if residence then .added else .abstain

theorem proxy_amplitude_priority (amplitude residence : Bool) :
    proxyCall amplitude residence = .baseline ↔ amplitude = true := by
  cases amplitude <;> cases residence <;> simp [proxyCall]

theorem proxy_added_iff (amplitude residence : Bool) :
    proxyCall amplitude residence = .added ↔ amplitude = false ∧ residence = true := by
  cases amplitude <;> cases residence <;> simp [proxyCall]

theorem proxy_never_aligned (amplitude residence : Bool) : proxyCall amplitude residence ≠ .aligned := by
  cases amplitude <;> cases residence <;> simp [proxyCall]

inductive CouplingCall where
  | within | exceeds | abstain
  deriving DecidableEq, Repr

/-- Here the supplied endpoint integers and margin are exact scale values. -/
def couplingCall (lo hi margin : Int) (ropeOK : Bool) : CouplingCall :=
  if (-margin ≤ lo ∧ hi ≤ margin) ∧ ropeOK = true then .within
  else if lo ≤ margin ∧ -margin ≤ hi then .abstain
  else .exceeds

theorem coupling_within_iff (lo hi margin : Int) (ropeOK : Bool) :
    couplingCall lo hi margin ropeOK = .within ↔
      (-margin ≤ lo ∧ hi ≤ margin) ∧ ropeOK = true := by
  unfold couplingCall
  split <;> simp_all
  split <;> simp_all

theorem coupling_exceeds_iff (lo hi margin : Int) (ropeOK : Bool)
    (ordered : lo ≤ hi) :
    couplingCall lo hi margin ropeOK = .exceeds ↔ margin < lo ∨ hi < -margin := by
  unfold couplingCall
  split
  · rename_i h
    rcases h with ⟨⟨hl, hh⟩, _⟩
    simp
    omega
  · split <;> simp_all <;> omega

inductive ReserveCall where
  | buffered | fragile | abstain
  deriving DecidableEq, Repr

def reserveCall (value high low : Int) (width limit : Nat) : ReserveCall :=
  if width > limit then .abstain
  else if value ≥ high then .buffered
  else if value ≤ low then .fragile
  else .abstain

theorem reserve_buffered_iff (value high low : Int) (width limit : Nat) :
    reserveCall value high low width limit = .buffered ↔ width ≤ limit ∧ high ≤ value := by
  by_cases hw : limit < width
  · simp [reserveCall, hw, Nat.not_le.mpr hw]
  · have limitOK : width ≤ limit := by omega
    by_cases h : high ≤ value
    · simp [reserveCall,hw,h,limitOK]
    · by_cases loOK : value ≤ low <;> simp [reserveCall,hw,h,loOK]

inductive ModelCall where
  | routed | reduced | abstain
  deriving DecidableEq, Repr

def modelCall (delta minimum : Int) (bestIsRouted : Bool) : ModelCall :=
  if delta < minimum then .abstain else if bestIsRouted then .routed else .reduced

theorem model_at_threshold (minimum : Int) (bestIsRouted : Bool) :
    modelCall minimum minimum bestIsRouted = if bestIsRouted then .routed else .reduced := by
  simp [modelCall]

#print axioms trace_abstain_iff
#print axioms trace_alignment_iff
#print axioms trace_added_iff
#print axioms trace_baseline_iff
#print axioms proxy_amplitude_priority
#print axioms proxy_added_iff
#print axioms proxy_never_aligned
#print axioms coupling_within_iff
#print axioms coupling_exceeds_iff
#print axioms reserve_buffered_iff
#print axioms model_at_threshold
end RhoDyn
