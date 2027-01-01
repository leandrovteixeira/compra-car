# Sprint 28D — canonical receipt projection

The existing review inbox reads canonical application receipts for MY, FIPE and Spec from agent_review_cases through the Supabase adapter. Automatic evidence-based application does not write agent_reviews or modify immutable agent_findings. The case fingerprint must match the finding before its terminal status is projected. Unresolved historical model years and identity ambiguities retain their review state.

The adapter paginates the bounded case set and fails explicitly on read failure. No page, action, control or human approval is added. Production and Legacy remain untouched. Focused adapter tests pass (3); real QA source/MY projection probe passed (9 source links/9 MY cases); Flight Control probe passed with zero replan incidents. Typecheck/build passed. Root suites retain existing lint/test/format debt; see S28D_FORD_E2E_RESULTS.md. Browser visual validation was not performed.
