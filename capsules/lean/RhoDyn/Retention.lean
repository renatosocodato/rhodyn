import Std
namespace RhoDyn.Retention

def totalBytes (bytes : α → Nat) (jobs : List α) : Nat := (jobs.map bytes).sum

/-- Drop the oldest item until the suffix fits. The list is oldest first. -/
def trimBytes (bytes : α → Nat) (cap : Nat) : List α → List α
  | [] => []
  | job :: rest =>
    if totalBytes bytes (job :: rest) ≤ cap then job :: rest else trimBytes bytes cap rest

theorem trim_suffix (bytes : α → Nat) (cap : Nat) (jobs : List α) :
    ∃ n, trimBytes bytes cap jobs = jobs.drop n := by
  induction jobs with
  | nil => exact ⟨0,rfl⟩
  | cons job rest ih =>
    rw [trimBytes]
    split
    · exact ⟨0,rfl⟩
    · obtain ⟨n,eq⟩ := ih
      exact ⟨n+1,eq⟩

theorem trim_byte_bound (bytes : α → Nat) (cap : Nat) (jobs : List α) :
    totalBytes bytes (trimBytes bytes cap jobs) ≤ cap := by
  induction jobs with
  | nil => simp [trimBytes,totalBytes]
  | cons job rest ih =>
    rw [trimBytes]
    split <;> assumption

/-- Among suffixes respecting the byte cap, retention keeps the longest. -/
theorem trim_longest (bytes : α → Nat) (cap : Nat) (jobs : List α) (skip : Nat)
    (fits : totalBytes bytes (jobs.drop skip) ≤ cap) :
    (jobs.drop skip).length ≤ (trimBytes bytes cap jobs).length := by
  induction jobs generalizing skip with
  | nil => simp [trimBytes]
  | cons job rest ih =>
    rw [trimBytes]
    split
    · exact (List.drop_sublist _ _).length_le
    · rename_i tooLarge
      cases skip with
      | zero => exact (tooLarge fits).elim
      | succ n => exact ih n fits

/-- Apply expiry, maximum count and maximum ZIP bytes, in that order. -/
def plan (fresh : α → Bool) (bytes : α → Nat) (maxCount maxBytes : Nat) (jobs : List α) :=
  let eligible := jobs.filter fresh
  trimBytes bytes maxBytes (eligible.drop (eligible.length - maxCount))

theorem plan_bounds (fresh : α → Bool) (bytes : α → Nat) (maxCount maxBytes : Nat) (jobs : List α) :
    let kept := plan fresh bytes maxCount maxBytes jobs
    (∀ job ∈ kept, fresh job = true) ∧ kept.length ≤ maxCount ∧ totalBytes bytes kept ≤ maxBytes := by
  dsimp only [plan]
  obtain ⟨skip,eq⟩ := trim_suffix bytes maxBytes ((jobs.filter fresh).drop
    ((jobs.filter fresh).length - maxCount))
  have amount := trim_byte_bound bytes maxBytes ((jobs.filter fresh).drop
    ((jobs.filter fresh).length - maxCount))
  refine ⟨?_,?_,amount⟩
  · intro j member
    rw [eq] at member
    exact (List.mem_filter.mp (List.mem_of_mem_drop (List.mem_of_mem_drop member))).2
  · rw [eq,List.length_drop,List.length_drop]
    omega

/-- A prefix can expire before a monotone block of fresh jobs. -/
theorem fresh_suffix (fresh : α → Bool) (jobs : List α)
    (ordered : jobs.Pairwise (fun a b => fresh a = true → fresh b = true)) :
    ∃ n, jobs.filter fresh = jobs.drop n := by
  induction jobs with
  | nil => exact ⟨0,rfl⟩
  | cons job rest ih =>
    have ⟨forward, tail⟩ := List.pairwise_cons.mp ordered
    cases h : fresh job
    · obtain ⟨n,eq⟩ := ih tail
      exact ⟨n+1,by simpa [h] using eq⟩
    · refine ⟨0,List.filter_eq_self.mpr ?_⟩
      intro candidate member
      rcases List.mem_cons.mp member with rfl | later
      · exact h
      · exact forward candidate later h

/-- The dry-run plan partitions the original ordered roster into the removed
    prefix and retained suffix. -/
theorem dry_run_partition (fresh : α → Bool) (bytes : α → Nat) (count cap : Nat) (jobs : List α)
    (ordered : jobs.Pairwise (fun a b => fresh a = true → fresh b = true)) :
    ∃ n, jobs = jobs.take n ++ plan fresh bytes count cap jobs ∧
      plan fresh bytes count cap jobs = jobs.drop n := by
  obtain ⟨aged,agedEq⟩ := fresh_suffix fresh jobs ordered
  obtain ⟨extra,bytesEq⟩ := trim_suffix bytes cap ((jobs.filter fresh).drop
    ((jobs.filter fresh).length - count))
  have composed : plan fresh bytes count cap jobs =
      jobs.drop (aged + ((jobs.filter fresh).length - count) + extra) := by
    unfold plan
    rw [bytesEq]
    -- Hold the count computed on the eligible list fixed while composing the drops.
    conv => lhs; arg 2; arg 2; rw [agedEq]
    rw [List.drop_drop,List.drop_drop,Nat.add_assoc]
  exact ⟨_,by rw [composed,List.take_append_drop],composed⟩

#print axioms trim_longest
#print axioms plan_bounds
#print axioms dry_run_partition
end RhoDyn.Retention
