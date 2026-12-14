import Std
namespace RhoDyn.Bundle

def manifestRows (digest : List UInt8 → String) (payload : List (String × List UInt8)) :=
  payload.map (fun entry => (entry.1, entry.2.length, digest entry.2))

theorem manifest_paths (digest : List UInt8 → String) (payload : List (String × List UInt8)) :
    (manifestRows digest payload).map Prod.fst = payload.map Prod.fst := by
  simp [manifestRows, Function.comp_def]

/-- Every listed byte count and digest comes from a payload member, and every
    payload member supplies a record. The digest is an arbitrary function. -/
theorem manifest_entry (digest : List UInt8 → String) (payload : List (String × List UInt8))
    (name : String) (size : Nat) (value : String) :
    (name, size, value) ∈ manifestRows digest payload ↔
      ∃ bytes, (name, bytes) ∈ payload ∧ bytes.length = size ∧ digest bytes = value := by
  simp [manifestRows]
  constructor
  · rintro ⟨_, bytes, member, rfl, fields⟩
    exact ⟨bytes, member, fields⟩
  · rintro ⟨bytes, member, fields⟩
    exact ⟨name, bytes, member, rfl, fields⟩

/-- All names other than the manifest itself are listed exactly once when
    the underlying payload names are distinct and exclude the manifest. -/
theorem archive_coverage (digest : List UInt8 → String)
    (payload : List (String × List UInt8))
    (distinct : (payload.map Prod.fst).Nodup)
    (noManifest : "manifest.json" ∉ payload.map Prod.fst) :
    ("manifest.json" :: (manifestRows digest payload).map Prod.fst).Nodup ∧
    ∀ name, name ∈ "manifest.json" :: payload.map Prod.fst ↔
      name = "manifest.json" ∨ name ∈ (manifestRows digest payload).map Prod.fst := by
  rw [manifest_paths]
  exact ⟨List.nodup_cons.mpr ⟨noManifest, distinct⟩, fun _ => List.mem_cons⟩

/-- The example groups are an initial sublist, preserving order and multiplicity. -/
theorem group_examples (groups : List α) :
    (groups.take 5).Sublist groups ∧ (groups.take 5).length = min 5 groups.length :=
  ⟨List.take_sublist _ _, List.length_take⟩

def payloadNames : List String :=
  ["README.md", "input_rows.csv", "parameter_provenance.json", "parameter_provenance.md",
   "parameters.json", "report.md", "result.json", "result_rows.csv"]

example : ("manifest.json" :: payloadNames).Nodup := by decide

#print axioms manifest_entry
#print axioms archive_coverage
#print axioms group_examples
end RhoDyn.Bundle
