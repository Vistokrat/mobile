# Join Flutter JSON events by test ID. A loading or skipped event is not a pass.
[
  "Resuming at the deadline commits one real Rust decision and restores control",
  "A timed deal survives practice and a profile switch at 320 dp",
  "Real Flutter root, secretary preview, save, reopen, live deal",
  "FRB → Rust → SQLite: deal, invalid action, manual book, replay",
  "Rust statistics agree with the solo journal and exclude other profiles",
  "Default convention examples match a record made through the Rust engine",
  "TLC private snapshots from actual Rust All five native presets are valid offers at every table size",
  "TLC private snapshots from actual Rust Real Rust guest starts with agreed dealer 3, follows two deals and rejects fake credit",
  "TLC private snapshots from actual Rust Nearby guest club closure A decline needs a fresh vote and an audited close preserves the score",
  "TLC private snapshots from actual Rust Nearby guest club closure An unanswered vote times out even with a foreign acknowledgement",
  "TLC private snapshots from actual Rust Nearby guest club closure Rejects an otherwise final snapshot with unsolicited",
  "TLC private snapshots from actual Rust Nearby guest club closure Rejects an otherwise final snapshot with wrong ballot",
  "TLC private snapshots from actual Rust Nearby guest club closure Rejects an otherwise final snapshot with tampered balances",
  "TLC private snapshots from actual Rust 2 seats and ten tricks",
  "TLC private snapshots from actual Rust 3 seats and ten tricks",
  "TLC private snapshots from actual Rust 4 seats and ten tricks",
  "TLC private snapshots from actual Rust 5 seats and ten tricks",
  "TLC private snapshots from actual Rust 6 seats and ten tricks"
] as $required
| if (last | .type != "done" or .success != true) then error("Incomplete Flutter report") else . end
| [ .[] | select(.type == "testDone") ] as $results
| [ .[] | select(.type == "testStart") | .test ] as $starts
| if (($starts | unique_by(.id) | length) != ($starts | length)
      or ($results | unique_by(.testID) | length) != ($results | length))
  then error("Duplicate test ID") else . end
| [ $results[] | select(.skipped == false and .hidden == false and .result == "success") | .testID ] as $ok
| [ $starts[] | select(.metadata.skip == false and (.id as $id | $ok | index($id) != null)) | .name ] as $passed
| ($required - $passed) as $missing
| if ($missing | length) != 0 then error("Missing native passes \($missing)")
  else "Confirmed \($required | length) native integration tests" end
