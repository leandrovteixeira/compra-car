# Sprint 27 — Interactive Configurator Evidence Adapter (Stellantis pilot)

Status: **foundation only; no browser runtime wired, no live site extraction and no QA deployment**.

## Purpose

Treat brand configurators as an additional primary-source evidence channel in the existing
Brand Connector → Evidence Collector → Classifier → Spec Agent pipeline. This must not
replace canonical spec reconciliation or the existing Vincular / Aprender / Ambos / Rejeitar
review flow.

## Runtime contract (next increment)

1. Brand Connector discovers official URLs and maps model/trim/MY/market.
2. Site-specific browser driver operates a finite-state machine:
   ENTRY → MODEL_SELECTED → TRIM_SELECTED → CONFIGURATION_READY →
   STANDARD_EQUIPMENT → PACKAGES → OPTIONS → COMPLETE.
3. At each state, prefer permitted structured application data (JSON / documented
   endpoints available to the normal session) over DOM; use semantic browser
   selectors as fallback. Never click by absolute coordinates.
4. Collect raw label, availability, package membership, price (with currency),
   navigation trace, source URL, timestamp, full text snippet and exact MMV identity.
5. Feed each observation through the pure normalizer in
   `scripts/agents/configurator/configurator-evidence.ts`. Do not persist or
   apply to product_specs until the established review/reconciliation contracts
   are satisfied.
6. Handle brand-specific components through driver strategies. Do not assume all
   Fiat, Jeep, Ram, Peugeot and Citroën configurators share an identical backend
   until the real URLs and response structures are inspected.

## Safety and correctness

- Read-only browsing: no checkout, quote submission, lead creation or mutation.
- Do not bypass CAPTCHA, access controls, rate limiting or anti-bot measures.
- Enforce official-domain allowlists, bounded navigation steps, retries, timeouts,
  page count and request budget. Redirects and external content must be verified.
- Detect change of selected trim after every interaction; fail closed on unknown
  MY or version instead of inheriting specs across trims.
- STD, OPT, UNAVAILABLE and UNKNOWN are distinct. Missing HTML means UNKNOWN.
- Do not infer that a configurable package is standard equipment.
- Preserve evidence for every finding; ambiguous raw statuses remain in review.
- Guard cost and telemetry with existing agent budget, including zero-AI default
  for deterministic extraction.

## Automated acceptance suite (required before QA activation)

- One model with at least 3 trims and at least 2 optional packs.
- Validate all trims, model years, STD/OPT distinctions, prices, and package nesting.
- Fixture replay, selector-change simulation, redirect/captcha failure, retry limits,
  mid-navigation trim switch and no-cross-MMV tests.
- Integrate the browser adapter behind an explicit feature flag (default disabled).
- Verify that the downstream finding/review pipeline receives evidence without
  auto-approval of uncertain findings.
- Run pnpm lint, typecheck, test, format:check and build; compare against baseline
  failures; only then conduct a read-only QA pilot against an official configurator.

## Remaining

- Inspect the actual Stella​ntis configurator implementations and allowed access.
- Bind to existing source/evidence and telemetric domain contracts.
- Create the navigational drivers and record/replay fixtures.
- Obtain test outcomes; this foundation has **not** been executed in CI.
