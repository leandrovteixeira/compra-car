# Sprint 27F — Coverage Recovery and MY-Specific Source Resolution

Verified on 2026-12-02, QA only. Product 1236: Ford Ranger XLS 3.0 V6 MY2027.

## Baseline, measured
- PDF rows: 107 (immutable source run `78fa9f43-660f-44e6-abf2-7ea131128758`).
- First fusion: 42 corroborated / 54 PDF-only / 11 ambiguous.
- Latest fusion: `599e66c8-b63f-45bc-a20e-696ded9fc4aa` — **58 corroborated, 40 PDF-only, 9 ambiguous**, 68 HTML claims. Full HTML live, 0 LLM calls.
- 40 PDF-only: 38 rows reading NOT_AVAILABLE in the older PDF matrix; 1 STANDARD (freio de mão eletrônico); 1 PRESENT but quantity 6 not corroborated (alto-falantes).
- 9 ambiguous: 8 technical/dimensional values whose full MY2027 HTML values are present, and the cropped PDF "4WU" vs version-specific 4WD.
- 2 product specs already saved and confirmed (Bluetooth CO_0007 and multimedia CO_0019); 40 legacy review cases remain WAITING. This new fusion is analysis-only, not another 58-case publication. No duplicate reviews.
- Source PDF page 2 has **five columns in equipment blocks but six numeric columns in technical specifications**. Do NOT assume XLS is the third cell in every block. Manufacturer catalog footer states 9/2026; publication date alone does NOT certify a given model year.

## S27F source quality rules (implement next)
1. **Section-specific geometry**: schema `EQUIPMENT_5_COLUMN` vs `TECHNICAL_6_COLUMN`; validate real headers or multiple independent engine/torque/year-specific anchors. Never shift by heuristic alone.
2. **MY2027 HTML direct authority**: allow separately-scoped `HTML_MY_VERIFIED` for exact numeric values explicitly stated on the verified XLS V6 2027 page: 2266 kg curb weight, 1054 kg payload, 800 mm wading, 80 L tank, 1884 mm height, 2208 mm mirror width, 5370 mm length, 3270 mm wheelbase, and 4WD drivetrain. Preserve PDF contradiction/geometry notes in trace. No false two-source corroboration.
3. **Absence requires explicit evidence**: 38 PDF NOT_AVAILABLE entries remain `PDF_ONLY_MY_UNVERIFIED` unless a MY2027-specific official equipment matrix, verified carryover policy, or another explicit manufacturer version source confirms absence. Absence from HTML means `NOT_MENTIONED`, never `NOT_AVAILABLE`.
4. **Partial presence**: official page confirms loudspeakers but not count (PDF says 6). Store `PRESENT_QUANTITY_UNVERIFIED`; do not create a confirmed numeric count from presence alone.
5. **Distinct source-level vs vocabulary-level reviews**: once a manufacturer PDF is attested for variant + MY + column mapping, review the source ONCE and resolve a batch of binary absences as proven by that source, rather than requesting 38 separate canonicalization decisions. Alias reuse remains independent from source authority.
6. **Canonical mapping and persistence**: approved label aliases reuse automatically; numeric stored in `specs.unit`, displayed via `display_unit_pt` and `display_multiplier`. For PW_0012, preserve 600 Nm in storage and render 61.2 kgfm. No unverified unit conversion. Old pending review cases must not be marked APPROVED just because a worker claimed them; explicit system-auto provenance and receipt are required.
7. **Coverage dashboard**: track `EXTRACTED`, `MY_VERIFIED`, `VALUE_VERIFIED`, `CANONICAL_MATCHED`, `APPLIED`, `SOURCE_PENDING`, `CONFLICT`, `NOT_MENTIONED`; show both denominator/source-row counts and value-type coverage, including verified absence.
8. **Acceptance**: target at least 95% source-row resolution with auditable values OR explicit verified absences whenever manufacturer documents support it, without hallucinating the rest. Items with insufficient evidence remain pending with actionable reason and next source target. Use only deterministic/free steps before authorizing another paid extraction.

## S27E corrections delivered (2026-12-02)
- Fixed approved alias reuse validator to distinguish storage Nm from displayed kgfm via correct numeric factor; updated SQL and tested atomic Torque 600 Nm acceptance in a rolled-back transaction. Did not alter original Ranger product specs.
- Removed two false source-quality blocks: headlamp height adjustment and tie-down cargo points are equipment, not technical dimensions.
- HTML version-specific parser now checks App Ford section and a small audited set of exact Ford spelling variants. Separates loudspeaker presence from unverified numeric count.
- Verified CI; QA worker deployed and latest fusion measured; no paid OpenAI usage or canonical writes.

## Timing / scope
Second-version real test stays after source coverage and generalized collector binding. Do not enable broad autonomy or promote any Sprint 27 changes to Production without a QA regression and source-level acceptance.
