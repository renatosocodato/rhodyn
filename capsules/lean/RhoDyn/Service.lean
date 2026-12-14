import Std
namespace RhoDyn

inductive ServiceOperation where
  | validate | residence | coupling | reserve | compare | markdown
  deriving DecidableEq, Repr

def operationName : ServiceOperation → String
  | .validate => "validate"
  | .residence => "score_residence"
  | .coupling => "decide_coupling"
  | .reserve => "summarize_reserve"
  | .compare => "compare_models"
  | .markdown => "export_markdown"

def decodeOperation (name : String) : Option ServiceOperation :=
  if name = "validate" then some .validate
  else if name = "score_residence" then some .residence
  else if name = "decide_coupling" then some .coupling
  else if name = "summarize_reserve" then some .reserve
  else if name = "compare_models" then some .compare
  else if name = "export_markdown" then some .markdown
  else none

theorem operation_roundtrip (operation : ServiceOperation) :
    decodeOperation (operationName operation) = some operation := by
  cases operation <;> decide

theorem operation_name_unique (a b : ServiceOperation) (h : operationName a = operationName b) :
    a = b := by
  have decoded := congrArg decodeOperation h
  simpa only [operation_roundtrip, Option.some.injEq] using decoded

def schemaGate (issues : List α) (compute : Unit → β) : Option β :=
  match issues with
  | [] => some (compute ())
  | _ :: _ => none

theorem schema_gate_success_iff (issues : List α) (compute : Unit → β) :
    (schemaGate issues compute).isSome = true ↔ issues = [] := by
  cases issues <;> simp [schemaGate]

theorem schema_gate_reject (issue : α) (rest : List α) (f g : Unit → β) :
    schemaGate (issue :: rest) f = schemaGate (issue :: rest) g := rfl

#print axioms schema_gate_success_iff
#print axioms schema_gate_reject
#print axioms operation_roundtrip
#print axioms operation_name_unique
end RhoDyn
