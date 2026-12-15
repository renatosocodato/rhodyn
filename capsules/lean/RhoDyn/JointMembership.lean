import RhoDyn.JointCutoff

namespace RhoDyn

inductive CutoffClass where
  | fixed | tied | excluded
  deriving DecidableEq

private def inClass (classify : α → CutoffClass) (cls : CutoffClass) (x : α) : Bool :=
  decide (classify x = cls)

private def andMask (p q : α → Bool) (x : α) : Bool := p x && q x

private def inCell (left right : α → CutoffClass) (a b : CutoffClass) : α → Bool :=
  andMask (inClass left a) (inClass right b)

private theorem andMask_comm (p q : α → Bool) : andMask p q = andMask q p :=
  funext fun _ => Bool.and_comm _ _

private theorem andMask_assoc (p q r : α → Bool) :
    andMask (andMask p q) r = andMask p (andMask q r) :=
  funext fun _ => Bool.and_assoc _ _ _

/-- Only the tied class allows either membership decision. -/
def AllowedByCutoff (roster : List α) (classify : α → CutoffClass) (pick : α → Bool) : Prop :=
  ∀ x ∈ roster, (classify x = .fixed → pick x = true) ∧
    (classify x = .excluded → pick x = false)

/-- The mask respects the cutoff and fills exactly its tied places. -/
def CutoffMask (roster : List α) (classify : α → CutoffClass) (pick : α → Bool)
    (slots : Nat) : Prop :=
  AllowedByCutoff roster classify pick ∧ roster.countP (andMask (inClass classify .tied) pick) = slots

/-- The identities selected by both masks, counted on the shared roster. -/
def membershipOverlap (roster : List α) (p q : α → Bool) : Nat :=
  roster.countP (andMask p q)

/-- The arithmetic model's capacities computed on a single paired roster. -/
def rosterJointCutoff (roster : List α) (left right : α → CutoffClass)
    (leftSlots rightSlots : Nat) : JointCutoffTable :=
  let cell := fun a b => roster.countP (inCell left right a b)
  ⟨⟨leftSlots, rightSlots, cell .tied .fixed, cell .fixed .tied, cell .tied .tied⟩,
    cell .tied .excluded, cell .excluded .tied, cell .fixed .fixed, cell .fixed .excluded⟩

private theorem count_restrict (roster : List α) (p q : α → Bool)
    (included : ∀ a ∈ roster, p a = true → q a = true) :
    roster.countP p ≤ roster.countP q := by
  induction roster with
  | nil => simp
  | cons a xs ih =>
    have tail := ih (fun x hx => included x (by simp [hx]))
    cases hp : p a
    · cases hq : q a <;> simp [hp, hq, List.countP_cons] <;> omega
    · have hq := included a (by simp) hp
      simp [hp, hq, List.countP_cons, tail]

private theorem count_submask (roster : List α) (p q : α → Bool) :
    roster.countP (andMask p q) ≤ roster.countP p :=
  count_restrict roster _ _ (by
    intro x _ h
    simp [andMask] at h
    exact h.1)

private theorem count_three_classes (roster : List α) (pick : α → Bool)
    (classify : α → CutoffClass) :
    roster.countP pick = roster.countP (andMask (inClass classify .fixed) pick) +
      roster.countP (andMask (inClass classify .tied) pick) +
      roster.countP (andMask (inClass classify .excluded) pick) := by
  induction roster with
  | nil => simp
  | cons a xs ih =>
    cases hp : pick a <;> cases hc : classify a <;>
      simp [List.countP_cons, andMask, inClass, hp, hc] at ih ⊢ <;> omega

private theorem count_overlap_parts (roster : List α) (left right : α → CutoffClass)
    (p q : α → Bool) (okP : AllowedByCutoff roster left p) (okQ : AllowedByCutoff roster right q) :
    roster.countP (andMask p q) =
      roster.countP (inCell left right .fixed .fixed) +
      roster.countP (andMask (inCell left right .tied .fixed) p) +
      roster.countP (andMask (inCell left right .fixed .tied) q) +
      roster.countP (andMask (inCell left right .tied .tied) (andMask p q)) := by
  induction roster with
  | nil => rfl
  | cons a xs ih =>
    have pRules := okP a (by simp)
    have qRules := okQ a (by simp)
    have tail := ih (fun x hx => okP x (by simp [hx])) (fun x hx => okQ x (by simp [hx]))
    cases hL : left a <;> cases hR : right a <;> cases hp : p a <;> cases hq : q a <;>
      simp [hL, hR, hp, hq] at pRules qRules <;>
      simp [List.countP_cons, andMask, inCell, inClass, hL, hR, hp, hq] at tail ⊢ <;> omega

private theorem shared_count_inequality (roster : List α) (shared p q : α → Bool) :
    roster.countP (andMask shared p) + roster.countP (andMask shared q) ≤
      roster.countP shared + roster.countP (andMask shared (andMask p q)) := by
  induction roster with
  | nil => simp
  | cons a xs ih =>
    cases hs : shared a <;> cases hp : p a <;> cases hq : q a <;>
      simp [List.countP_cons, andMask, hs, hp, hq] at ih ⊢ <;> omega

private theorem intersect_tied_right (roster : List α) (left right : α → CutoffClass) (p : α → Bool) :
    roster.countP (andMask (inClass left .tied) p) =
      roster.countP (andMask (inCell left right .tied .fixed) p) +
      roster.countP (andMask (inCell left right .tied .tied) p) +
      roster.countP (andMask (inCell left right .tied .excluded) p) := by
  simp only [inCell, andMask_assoc]
  have swap (cls : CutoffClass) : andMask (inClass right cls) (andMask (inClass left .tied) p) =
      andMask (inClass left .tied) (andMask (inClass right cls) p) := by
    rw [← andMask_assoc, andMask_comm (inClass right cls), andMask_assoc]
  simpa only [swap] using count_three_classes roster (andMask (inClass left .tied) p) right

/-- Every pair of qualifying masks gives a feasible allocation of the
    abstract optional slots. This direction counts roster occurrences. -/
theorem mask_overlap_possible (roster : List α) (left right : α → CutoffClass)
    (p q : α → Bool) (s t : Nat)
    (hp : CutoffMask roster left p s) (hq : CutoffMask roster right q t) :
    (rosterJointCutoff roster left right s t).Possible (membershipOverlap roster p q) := by
  unfold membershipOverlap
  let c := fun a b => inCell left right a b
  let x := roster.countP (andMask (c .tied .fixed) p)
  let y := roster.countP (andMask (c .fixed .tied) q)
  let i := roster.countP (andMask (c .tied .tied) p)
  let j := roster.countP (andMask (c .tied .tied) q)
  let z := roster.countP (andMask (c .tied .tied) (andMask p q))
  have leftParts : s = x + i + roster.countP (andMask (c .tied .excluded) p) :=
    hp.2.symm.trans (intersect_tied_right roster left right p)
  have rightParts : t = y + j + roster.countP (andMask (c .excluded .tied) q) := by
    rw [← hq.2]
    have swap (cls : CutoffClass) : inCell right left .tied cls = inCell left right cls .tied :=
      andMask_comm _ _
    simpa only [y, j, c, swap] using intersect_tied_right roster right left q
  have maxLOut := count_submask roster (c .tied .excluded) p
  have maxROut := count_submask roster (c .excluded .tied) q
  have zi : z ≤ i := count_restrict roster _ _ (by
    intro a _ h
    simp [andMask] at h ⊢
    exact ⟨h.1, h.2.1⟩)
  have zj : z ≤ j := count_restrict roster _ _ (by
    intro a _ h
    simp [andMask] at h ⊢
    exact ⟨h.1, h.2.2⟩)
  have shared := shared_count_inequality roster (c .tied .tied) p q
  have overlap := count_overlap_parts roster left right p q hp.1 hq.1
  refine ⟨x + y + z, ⟨x, y, i, j, z, count_submask roster _ _, count_submask roster _ _,
    ?_, ?_, ?_, ?_, zi, zj, shared, rfl⟩, ?_⟩
  all_goals simp only [rosterJointCutoff] at *
  · omega
  · change s ≤ x + i + roster.countP (c .tied .excluded)
    omega
  · omega
  · change t ≤ y + j + roster.countP (c .excluded .tied)
    omega
  · change _ = _ + (x + y + z)
    rw [overlap]
    simp only [x, y, z, c, Nat.add_assoc]

private def orMask (p q : α → Bool) (x : α) : Bool := p x || q x

private def outsideMask (p q : α → Bool) (x : α) : Bool := p x && !q x

private def Supported (p pool : α → Bool) : Prop := ∀ x, p x = true → pool x = true

private theorem choose_count [DecidableEq α] (roster : List α) (pool : α → Bool)
    (n : Nat) (unique : roster.Nodup) (room : n ≤ roster.countP pool) :
    ∃ pick : α → Bool, Supported pick pool ∧ roster.countP pick = n := by
  induction roster generalizing n with
  | nil =>
    have : n = 0 := by simpa using room
    exact ⟨fun _ => false, by simp [Supported], by simp [this]⟩
  | cons a xs ih =>
    have ⟨absent, tailUnique⟩ := List.nodup_cons.mp unique
    by_cases inPool : pool a = true
    · cases n with
      | zero => exact ⟨fun _ => false, by simp [Supported], by simp⟩
      | succ n =>
        have tailRoom : n ≤ xs.countP pool := by
          simp [List.countP_cons, inPool] at room
          omega
        obtain ⟨pick, within, tally⟩ := ih n tailUnique tailRoom
        let extend := fun x => decide (x = a) || pick x
        have tailCount : xs.countP extend = xs.countP pick := by
          apply List.countP_congr
          intro x hx
          have distinct : x ≠ a := fun h => absent (h ▸ hx)
          simp [extend, distinct]
        refine ⟨extend, ?_, ?_⟩
        · intro x h
          by_cases eq : x = a
          · simpa [eq] using inPool
          · exact within x (by simpa [extend, eq] using h)
        · simp [List.countP_cons, extend, tailCount, tally, Nat.succ_eq_add_one]
    · have tailRoom : n ≤ xs.countP pool := by simpa [List.countP_cons, inPool] using room
      obtain ⟨pick, within, tally⟩ := ih n tailUnique tailRoom
      have omitted : pick a = false := Bool.eq_false_iff.mpr (fun h => inPool (within a h))
      exact ⟨pick, within, by simp [List.countP_cons, omitted, tally]⟩

private theorem split_outside (roster : List α) (pool pick : α → Bool)
    (within : Supported pick pool) :
    roster.countP pool = roster.countP pick + roster.countP (outsideMask pool pick) := by
  induction roster with
  | nil => simp
  | cons a xs ih =>
    cases hq : pick a
    · cases hp : pool a <;> simp [List.countP_cons, outsideMask, hp, hq] <;> omega
    · have hp := within a hq
      simp [List.countP_cons, outsideMask, hp, hq]
      omega

private theorem union_count (roster : List α) (p q : α → Bool)
    (disjoint : ∀ a, p a = true → q a = false) :
    roster.countP (orMask p q) = roster.countP p + roster.countP q := by
  induction roster with
  | nil => simp
  | cons a xs ih =>
    cases hp : p a
    · cases hq : q a <;> simp [List.countP_cons, orMask, hp, hq] <;> omega
    · have hq := disjoint a hp
      simp [List.countP_cons, orMask, hp, hq]
      omega

private theorem supported_outside (p q r : α → Bool) (h : Supported p (outsideMask q r)) :
    Supported p q := by
  intro a ha
  have within := h a ha
  simp [outsideMask] at within
  exact within.1

private theorem disjoint_outside (p q r : α → Bool) (h : Supported p (outsideMask q r)) :
    ∀ a, r a = true → p a = false := by
  intro a hr
  apply Bool.eq_false_iff.mpr
  intro hp
  have within := h a hp
  simp [outsideMask, hr] at within

private theorem supported_union (p q pool : α → Bool)
    (hp : Supported p pool) (hq : Supported q pool) : Supported (orMask p q) pool := by
  intro a h
  simp [orMask] at h
  exact h.elim (hp a) (hq a)

/-- Choose two masks from a common tie class with prescribed sizes and overlap. -/
private theorem choose_shared [DecidableEq α] (roster : List α) (pool : α → Bool)
    (i j z : Nat) (unique : roster.Nodup) (zi : z ≤ i) (zj : z ≤ j)
    (room : i + j ≤ roster.countP pool + z) :
    ∃ p q : α → Bool, Supported p pool ∧ Supported q pool ∧
      roster.countP p = i ∧ roster.countP q = j ∧ roster.countP (andMask p q) = z := by
  obtain ⟨common, hcommon, ncommon⟩ := choose_count roster pool z unique (by omega)
  let rest := outsideMask pool common
  have nrest : roster.countP pool = z + roster.countP rest := by
    rw [← ncommon]
    exact split_outside roster pool common hcommon
  obtain ⟨onlyP, hp, np⟩ := choose_count roster rest (i - z) unique (by omega)
  let rest' := outsideMask rest onlyP
  have nrest' : roster.countP rest = (i - z) + roster.countP rest' := by
    rw [← np]
    exact split_outside roster rest onlyP hp
  obtain ⟨onlyQ, hq, nq⟩ := choose_count roster rest' (j - z) unique (by omega)
  have allowQ := supported_outside _ _ _ hq
  have pOmit := disjoint_outside _ _ _ hp
  have qOmit := disjoint_outside _ _ _ allowQ
  have qSeparate := disjoint_outside _ _ _ hq
  have both : roster.countP (andMask (orMask common onlyP) (orMask common onlyQ)) =
      roster.countP common := by
    apply List.countP_congr
    intro a _
    cases hc : common a
    · cases ha : onlyP a
      · simp [andMask, orMask, hc, ha]
      · simp [andMask, orMask, hc, ha, qSeparate a ha]
    · simp [andMask, orMask, hc]
  refine ⟨orMask common onlyP, orMask common onlyQ,
    supported_union _ _ _ hcommon (supported_outside _ _ _ hp),
    supported_union _ _ _ hcommon (supported_outside _ _ _ allowQ), ?_, ?_, both.trans ncommon⟩
  · rw [union_count roster _ _ pOmit, ncommon, np]
    omega
  · rw [union_count roster _ _ qOmit, ncommon, nq]
    omega

private def assembleChoice (left right : α → CutoffClass)
    (againstFixed againstTied againstExcluded : α → Bool) (x : α) : Bool :=
  match left x with
  | .fixed => true
  | .excluded => false
  | .tied =>
    match right x with
    | .fixed => againstFixed x
    | .tied => againstTied x
    | .excluded => againstExcluded x

private theorem assembled_allowed (roster : List α) (left right : α → CutoffClass) (x i v : α → Bool) :
    AllowedByCutoff roster left (assembleChoice left right x i v) := by
  intro a _
  exact ⟨fun h => by simp [assembleChoice, h], fun h => by simp [assembleChoice, h]⟩

private theorem inCell_true {left right : α → CutoffClass} {a b : CutoffClass} {x : α} :
    inCell left right a b x = true ↔ left x = a ∧ right x = b := by
  simp [inCell, inClass, andMask]

private theorem count_assembled_cell (roster : List α) (left right : α → CutoffClass)
    (x i v : α → Bool) (cls : CutoffClass)
    (within : Supported (match cls with | .fixed => x | .tied => i | .excluded => v)
      (inCell left right .tied cls)) :
    roster.countP (andMask (inCell left right .tied cls) (assembleChoice left right x i v)) =
      roster.countP (match cls with | .fixed => x | .tied => i | .excluded => v) := by
  apply List.countP_congr
  intro a _
  constructor
  · intro h
    have parts : inCell left right .tied cls a = true ∧
        assembleChoice left right x i v a = true := by simpa [andMask] using h
    have ⟨l, r⟩ := inCell_true.mp parts.1
    cases cls <;> simpa [assembleChoice, l, r] using parts.2
  · intro h
    have atCell := within a h
    have ⟨l, r⟩ := inCell_true.mp atCell
    cases cls <;> simpa [andMask, atCell, assembleChoice, l, r] using h

private theorem count_shared_assembled (roster : List α) (left right : α → CutoffClass)
    (x i v y j w : α → Bool)
    (hi : Supported i (inCell left right .tied .tied)) :
    roster.countP (andMask (inCell left right .tied .tied)
      (andMask (assembleChoice left right x i v) (assembleChoice right left y j w))) =
      roster.countP (andMask i j) := by
  let p := assembleChoice left right x i v
  let q := assembleChoice right left y j w
  change roster.countP (andMask (inCell left right .tied .tied) (andMask p q)) = _
  apply List.countP_congr
  intro a _
  constructor
  · intro h
    have parts : inCell left right .tied .tied a = true ∧ p a = true ∧ q a = true := by
      simpa [andMask] using h
    have ⟨l, r⟩ := inCell_true.mp parts.1
    simpa [andMask, p, q, assembleChoice, l, r] using And.intro parts.2.1 parts.2.2
  · intro h
    have picks : i a = true ∧ j a = true := by simpa [andMask] using h
    have atCell := hi a picks.1
    have ⟨l, r⟩ := inCell_true.mp atCell
    simpa [andMask, atCell, p, q, assembleChoice, l, r] using picks

private theorem swap_cell (left right : α → CutoffClass) (a b : CutoffClass) :
    inCell left right a b = inCell right left b a := andMask_comm _ _

/-- Every feasible allocation has concrete masks on the duplicate-free
    identity roster. The two sides may resolve their cutoff ties independently. -/
theorem possible_overlap_masks [DecidableEq α] (roster : List α)
    (left right : α → CutoffClass) (s t n : Nat) (unique : roster.Nodup)
    (possible : (rosterJointCutoff roster left right s t).Possible n) :
    ∃ p q, CutoffMask roster left p s ∧ CutoffMask roster right q t ∧
      membershipOverlap roster p q = n := by
  unfold membershipOverlap
  rcases possible with ⟨optional, ⟨x, y, i, j, z, hx, hy, hli, hlu, hrj, hru, hzi, hzj, hshared, rfl⟩, rfl⟩
  simp only [rosterJointCutoff] at hx hy hli hlu hrj hru hshared ⊢
  let c := fun a b => inCell left right a b
  obtain ⟨pX, hxWithin, nx⟩ := choose_count roster (c .tied .fixed) x unique hx
  obtain ⟨qY, hyWithin, ny⟩ := choose_count roster (c .fixed .tied) y unique hy
  obtain ⟨pV, hvWithin, nv⟩ := choose_count roster (c .tied .excluded) (s - x - i) unique (by
    change s ≤ x + i + roster.countP (c .tied .excluded) at hlu
    omega)
  obtain ⟨qW, hwWithin, nw⟩ := choose_count roster (c .excluded .tied) (t - y - j) unique (by
    change t ≤ y + j + roster.countP (c .excluded .tied) at hru
    omega)
  obtain ⟨pI, qJ, hiWithin, hjWithin, ni, nj, nz⟩ :=
    choose_shared roster (c .tied .tied) i j z unique hzi hzj hshared
  let p := assembleChoice left right pX pI pV
  let q := assembleChoice right left qY qJ qW
  have pOK := assembled_allowed roster left right pX pI pV
  have qOK := assembled_allowed roster right left qY qJ qW
  have pFixed := count_assembled_cell roster left right pX pI pV .fixed hxWithin
  have pTied := count_assembled_cell roster left right pX pI pV .tied hiWithin
  have pExcluded := count_assembled_cell roster left right pX pI pV .excluded hvWithin
  have qFixed := count_assembled_cell roster right left qY qJ qW .fixed
    (by simpa only [c, swap_cell left right] using hyWithin)
  have qTied := count_assembled_cell roster right left qY qJ qW .tied
    (by simpa only [c, swap_cell left right] using hjWithin)
  have qExcluded := count_assembled_cell roster right left qY qJ qW .excluded
    (by simpa only [c, swap_cell left right] using hwWithin)
  refine ⟨p, q, ⟨pOK, ?_⟩, ⟨qOK, ?_⟩, ?_⟩
  · rw [intersect_tied_right roster left right p, pFixed, pTied, pExcluded]
    simp only [nx, ni, nv]
    omega
  · rw [intersect_tied_right roster right left q, qFixed, qTied, qExcluded]
    simp only [ny, nj, nw]
    omega
  · have shared := count_shared_assembled roster left right pX pI pV qY qJ qW hiWithin
    rw [count_overlap_parts roster left right p q pOK qOK, pFixed, swap_cell left right .fixed .tied,
      qFixed, shared]
    simp only [nx, ny, nz, Nat.add_assoc]

/-- Every feasible scalar overlap is attained and every pair of admissible
    masks maps to a feasible scalar overlap. -/
theorem roster_overlap_iff [DecidableEq α] (roster : List α) (left right : α → CutoffClass)
    (s t n : Nat) (unique : roster.Nodup) :
    (rosterJointCutoff roster left right s t).Possible n ↔
      ∃ p q, CutoffMask roster left p s ∧ CutoffMask roster right q t ∧
        membershipOverlap roster p q = n := by
  refine ⟨possible_overlap_masks roster left right s t n unique, ?_⟩
  rintro ⟨p, q, hp, hq, rfl⟩
  exact mask_overlap_possible roster left right p q s t hp hq

/-- The mask check used to verify concrete lists on an archived roster. -/
def cutoffMaskValid (roster : List α) (classify : α → CutoffClass)
    (pick : α → Bool) (slots : Nat) : Bool :=
  roster.all (fun a =>
    match classify a with
    | .fixed => pick a
    | .tied => true
    | .excluded => !pick a) &&
    roster.countP (andMask (inClass classify .tied) pick) == slots

theorem cutoffMaskValid_iff (roster : List α) (classify : α → CutoffClass)
    (pick : α → Bool) (slots : Nat) :
    cutoffMaskValid roster classify pick slots = true ↔ CutoffMask roster classify pick slots := by
  simp only [cutoffMaskValid, Bool.and_eq_true, List.all_eq_true, beq_iff_eq, CutoffMask, AllowedByCutoff]
  apply and_congr_left'
  constructor
  · intro valid a mem
    have row := valid a mem
    constructor
    · intro fixed
      simpa [fixed] using row
    · intro excluded
      simpa [excluded] using row
  · intro valid a mem
    obtain ⟨fixed, excluded⟩ := valid a mem
    cases cls : classify a
    · exact fixed cls
    · rfl
    · simp [excluded cls]

/-- Every admissible selection has the fixed identities and the requested
    number of tied identities. -/
theorem cutoffMask_size (roster : List α) (classify : α → CutoffClass)
    (pick : α → Bool) (slots : Nat) (valid : CutoffMask roster classify pick slots) :
    roster.countP pick = roster.countP (inClass classify .fixed) + slots := by
  rw [count_three_classes roster pick classify, valid.2]
  have fixed : roster.countP (andMask (inClass classify .fixed) pick) =
      roster.countP (inClass classify .fixed) := by
    apply List.countP_congr
    intro a ha
    constructor
    · intro h
      simp only [andMask, Bool.and_eq_true] at h
      exact h.1
    · intro h
      have chosen := (valid.1 a ha).1 (by simpa [inClass] using h)
      simp [andMask, h, chosen]
  have excluded : roster.countP (andMask (inClass classify .excluded) pick) = 0 := by
    suffices h : roster.countP (andMask (inClass classify .excluded) pick) =
        roster.countP (fun _ => false) by simpa using h
    apply List.countP_congr
    intro a ha
    constructor
    · intro h
      simp only [andMask, Bool.and_eq_true] at h
      have excluded := (valid.1 a ha).2 (by simpa [inClass] using h.1)
      simp [excluded] at h
    · intro h
      contradiction
  simp [fixed, excluded]

private theorem leftSize_eq_fixed_slots (roster : List α) (left right : α → CutoffClass) (s t : Nat) :
    (rosterJointCutoff roster left right s t).leftSize =
      roster.countP (inClass left .fixed) + s := by
  have cmp (cls : CutoffClass) :
      andMask (inClass right cls) (inClass left .fixed) = inCell left right .fixed cls :=
    andMask_comm _ _
  have split := count_three_classes roster (inClass left .fixed) right
  simp only [cmp] at split
  simp only [rosterJointCutoff, JointCutoffTable.leftSize]
  omega

/-- The lower and upper exchange bounds hold for every admissible pair and
    each is achieved by concrete masks on the same roster. -/
theorem roster_exchange_extrema [DecidableEq α] (roster : List α) (left right : α → CutoffClass)
    (s t : Nat) (unique : roster.Nodup) (room : (rosterJointCutoff roster left right s t).Enough) :
    let table := rosterJointCutoff roster left right s t
    let low := table.leftSize - table.maxOverlap
    let high := table.rightComplement.maxOverlap
    (∃ p q, CutoffMask roster left p s ∧ CutoffMask roster right q t ∧
      roster.countP p - membershipOverlap roster p q = low) ∧
    (∃ p q, CutoffMask roster left p s ∧ CutoffMask roster right q t ∧
      roster.countP p - membershipOverlap roster p q = high) ∧
    ∀ p q, CutoffMask roster left p s → CutoffMask roster right q t →
      low ≤ roster.countP p - membershipOverlap roster p q ∧
      roster.countP p - membershipOverlap roster p q ≤ high := by
  dsimp only
  have size (p : α → Bool) (chosen : CutoffMask roster left p s) :
      roster.countP p = (rosterJointCutoff roster left right s t).leftSize :=
    (cutoffMask_size roster left p s chosen).trans (leftSize_eq_fixed_slots roster left right s t).symm
  obtain ⟨⟨lo, loFits, loExchange⟩, ⟨hi, hiFits, hiExchange⟩, bounded⟩ :=
    joint_exchange_extrema (rosterJointCutoff roster left right s t) room
  obtain ⟨pLo, qLo, hpLo, hqLo, tallyLo⟩ := possible_overlap_masks roster left right s t lo unique loFits
  obtain ⟨pHi, qHi, hpHi, hqHi, tallyHi⟩ := possible_overlap_masks roster left right s t hi unique hiFits
  refine ⟨⟨pLo, qLo, hpLo, hqLo, ?_⟩, ⟨pHi, qHi, hpHi, hqHi, ?_⟩, ?_⟩
  · rw [size pLo hpLo, tallyLo, loExchange]
  · rw [size pHi hpHi, tallyHi, hiExchange]
  · intro p q hp hq
    rw [size p hp]
    exact bounded _ (mask_overlap_possible roster left right p q s t hp hq)

/-- On equal-size lists, each exchange changes two membership decisions. -/
theorem mask_discordance_eq_twice (roster : List α) (p q : α → Bool)
    (sameSize : roster.countP p = roster.countP q) :
    roster.countP (fun a => p a != q a) =
      2 * (roster.countP p - membershipOverlap roster p q) := by
  have relation := roster_discordance p q roster
  simp only [selectedCount, ← List.countP_eq_length_filter] at relation
  have bound := count_submask roster p q
  unfold membershipOverlap andMask at ⊢
  unfold andMask at bound
  omega

#print axioms mask_overlap_possible
#print axioms roster_overlap_iff
#print axioms cutoffMaskValid_iff
#print axioms roster_exchange_extrema
#print axioms mask_discordance_eq_twice
end RhoDyn
