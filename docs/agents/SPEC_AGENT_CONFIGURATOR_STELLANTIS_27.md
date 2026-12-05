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

## 2026-12-03 — Navigation orchestration increment

Implemented the dependency-injected `ConfiguratorBrowserPort` and bounded
`runConfiguratorDiscovery` in `scripts/agents/configurator/configurator-driver.ts`.
The adapter validates official source hosts, distinct trim identifiers, exact
trim/MY identity, every snapshot's selected trim, every observation's source
host and provenance trace; it also caps trims and evidence count and closes
the browser on both success and failure. Fixture-based Vitest scenarios are in
`configurator-driver.test.ts`.

Observed public site evidence: Jeep Compass and Peugeot 208 configurators expose
Version → Color → Optional Kits → Accessories → Summary steps. This does not
prove common backend code, accessible JSON APIs or selectors. The Jeep Compass
page can expose equipment and a model-year label, while the Peugeot 208 page
may occasionally report no standard equipment for a selected trim; this must
be treated as missing evidence, not evidence of absence.

**Not implemented:** Playwright/CDP port, live selector discovery, HTTP traffic
inspection, real browsing, integration to agent findings/review queue,
telemetry/budget runtime and QA pilot. No CI execution or deployment claimed.

## Cross-brand discovery extension — Volkswagen validation (2026-12-03)

Added `scripts/agents/configurator/configurator-detection.ts` with pure,
brand-neutral pattern recognition of configurable workflows: model, trim,
powertrain, color, interior, wheels, standard equipment, packages, options,
accessories and summary. Inputs are already-authorized page navigation labels,
title, URL and structured field **names**. The detector does not browse or
extract live content. Fixture tests cover VW's publicly described “Monte o Seu”
steps and its published URL field names (`modelYear-app`, `modelId-app`,
`trimName-app`, `options-app`) as well as a Peugeot-style journey and a
non-configurator page. URL parameters are discovery signals, **not** trusted
canonical identity or permission to run.

### VW-specific compliance gate

Public Volkswagen Brazil usage terms at
https://www.vw.com.br/pt/volkswagen/informacoes-legais.html sections 2.3,
2.4 and 3.1–3.2 restrict alternative technologies, commercial website use
and copying/distribution of content. The VW example must therefore remain
**detection/fixture only** pending an approved source-access arrangement or
legal clearance. Never activate crawler, browser bot, API interception,
structured data copying or routine commercial ingestion against VW from
this implementation. This restriction is separate from technical detection.

### Integration TODO

Replace the Stellantis-only brand/host type in configurator-driver with a
reviewed registry of brand host patterns and access policies; do not assume
host inclusion means permission. Feed recognized candidates from the existing
Brand Connector to a permission-gated browser adapter only after approval.
No live driver, QA deployment, remote extraction, or CI test run performed.

## 2026-12-03 — Access and factual reuse policy refinement

Source access and the copyright status of technical facts are different legal
questions. Brazilian Law 9.610/1998, art. 7 §§2–3, limits copyright protection
for database contents and the technical facts themselves. Volkswagen Brazil's
published website terms (§§2.3, 2.4, 3.1–3.3) still raise separate contractual
questions about non-page access methods, commercial website use and reproducing
protected site materials. An overbroad terms clause is not automatically an
universal legal prohibition; applicability requires counsel review.

Added `source-access-policy.ts`: the agent distinguishes metadata-only
DISCOVER, facts-only READ_PUBLIC_FACTS, AUTOMATED_BROWSE and BULK_INGEST.
Volkswagen remains REVIEW_REQUIRED for commercial facts reuse/automated access,
without asserting that facts are copyright-protected. Any live browser adapter
must explicitly consult the policy BEFORE launching navigation, and must fail
closed unless it returns ALLOW. The current orchestrator is not wired into this
policy because no live browser adapter exists yet; don't activate it as-is.

## 2026-12-03 — Behavior knowledge and preflight enforcement

Added `configurator-behaviors.ts` with 22 candidate interaction behaviors
covering model/MY/trim/powertrain selection, standard equipment, comparison,
pack nesting, dependencies/incompatibility, pricing, persistent state and
configuration summary. Behavioral cues are discovery heuristics only: the
browser driver must validate the resulting state and provenance before
creating evidence. They do not establish equipment availability.

Added `authorized-configurator-run.ts`: policy and exact HTTPS host checks
now happen before opening the injected browser. A REVIEW_REQUIRED/DENY source
cannot start a live session through this entrypoint. The original generic
`runConfiguratorDiscovery` remains callable for isolated fixtures; no live
Playwright adapter is provided and it MUST NOT be exported as a live entrypoint.
Synthetic tests cover blocked Volkswagen access, mismatched policy domain,
approved fixture and insecure URLs. No real Jeep authorization is inferred
from synthetic test permissions.

**Remaining blockers:** A real browser driver and hardening of runtime imports,
source registry, CI/QA test execution, telemetry, and evidence-to-review
integration. No live website was accessed by the new code, no deployment or
canonical database modification was performed. Tests committed but not run.

## 2026-12-03 — Brand Connector integration

The `run-brand-connector.ts` research pipeline now composes the existing
product source expansion with `withConfiguratorSourceIntelligence` for
both real-source and fixture research paths. The enrichment annotates already
proposed CONFIGURATOR entries using the research's own URL-matched evidence:
behavior names are **candidates**, not verified runtime navigation.
Unobserved dynamic behavior creates a warning; existing model pages are
unchanged and source types, persistence schema, explicit activation and
canonical specs contracts are preserved. The Brand Connector prompt documents
cross-brand interaction vocabulary and evidence limits. Pure regression tests
were written, but they were not executed because no checkout/dependency
installation was available in this environment. Next step: run the agents
Vitest/typecheck/build gates and inspect output for representative brand
fixtures; only after that integrate with the actual evidence collection queue.

## 2026-12-03 — Compass MY2027 and Peugeot 208 pilot

Read-only QA catalog lookup against Compra Car Staging
(`shfsjyjxmgwnlexmdkcs`) found Jeep Compass entries for MY2025 and
MY2026, but no Compass MY2027 and no Peugeot 208 products. This lookup
performed no INSERT/UPDATE/DELETE and did not alter canonical data.
Compass MY2026 had eight product rows across four distinct version
names; duplicates/identity reconciliation require independent review.

Publicly accessible source metadata (not a browser automation run):
- Jeep: https://www.jeep.com.br/compass/monte.html?mvs=675CA21
  listed 5 Compass 2027 configuration labels (Sport Flex, Longitude Flex,
  Longitude Night Eagle MHEV, Serie S MHEV, Blackhawk Hurricane Flex).
- Peugeot: https://www.peugeot.com.br/gama/peugeot-208/monte.html
  listed 3 208 26/27 configuration labels (Style, Allure, GT MHEV).
  The source reports no standard equipment found for one selected version.
  Treat this as UNKNOWN/coverage gap, not equipment unavailability.

Added deterministic `configurator-official-pilot.test.ts` to ensure
both manufacturer navigation patterns are recognized and the Peugeot
empty-equipment response never becomes UNAVAILABLE. Added an explicitly
fixture-only Jeep/Peugeot Brand Connector research provider, used
solely when `--provider fixture --mode discover` is requested. The
initial full CLI fixture run failed because the old generic fixture
only supported Volkswagen; the specific pilot fixtures fixed that
test setup issue. Source metadata and versions are synthetic inputs
grounded in public page descriptions, not real extraction.

GitHub Actions run 47188547144 passed 31 isolated tests, Jeep and
Peugeot fixture CLI executions, agent TypeScript and targeted ESLint.
The build step was still running when this entry was first prepared.
No paid OpenAI connector call, browser automation, spec extraction,
MMV creation, migration, QA mutation or production deployment took place.

Remaining: actual authorized live Brand Connector research, real browser
driver, evidence-to-spec pipeline integration, downstream MMV identity
reconciliation, and explicit QA approval for any persistent writes.

## 2026-12-03 — Read-only Spec Agent handoff

Added `configurator-spec-handoff.ts` to project per-trim configurator evidence
into the existing `SpecDocument27` and `SpecObservation27` domain contracts.
It requires an externally resolved, explicit productId/MY, rejects any mixed
brand/model/trim/MY, preserves per-item manufacturer URL/hash/time evidence,
and maps STD/OPT/UNAVAILABLE into STANDARD/OPTIONAL/NOT_AVAILABLE. Unknown or
review-needed statuses are excluded from reconciliation and reported as skipped.
The resulting source document is always marked `completeEquipmentInventory:false`,
so absent equipment is never inferred as NOT_AVAILABLE merely because a
configurator hides or omits an item. Pack context is preserved in `feature`.
The bridge never mutates catalogs, creates MMVs, approves aliases, calls AI or
writes any product_specs. The canonical data and review pipeline remain
unchanged. The associated tests exercise the real pure reconciliation kernel.

This is an evidence handoff layer only, **not** a live browser driver or
a source authorization. Browser implementation and permit-gated live pilot
remain separate tasks.

## 2026-12-03 — Playwright-compatible browser adapter and Chromium smoke

Added `playwright-configurator-port.ts`, an injectable Playwright Page adapter
that navigates the official page structure via semantic text/interactive control
labels instead of pixel coordinates. It derives version labels from visible
buttons/labels, validates the live selected configuration using the "Seu carro"
summary before and during capture, then extracts *visible standard equipment*
with exact version/URL/time provenance. A live browser runtime is intentionally
not included in the application bundle; the supported Playwright Page is
injected by an authorized worker, and no live-site CLI is enabled.

The GitHub Actions runner installs Playwright 1.65.2 in an isolated temporary
harness and uses the runner's Chromium-compatible Chrome browser to execute
`playwright-browser-smoke.mjs`. Every HTTP request is intercepted and
fulfilled with a synthetic site document; **no real Jeep, Peugeot or other
external configurator was contacted**. The synthetic page changes selected
trim and equipment in response to real browser clicks. The smoke verifies
2 trims, 4 standard equipment observations, no trim contamination, and
reconciles those observations using the actual pure Sprint 27 Spec Agent
kernel (no DB writes).

The browser UI test revealed that adjacent version buttons can share a
single `innerText` line; selector discovery was changed to prefer
interactive-element text to avoid this misclassification.

**Coverage constraint:** the adapter currently implements standard equipment
capture, *not* genuine option/package navigation or prices. Each snapshot
now reports CAPTURED, EMPTY or UNSUPPORTED coverage by trim and section;
`runConfiguratorDiscovery` blocks canonical application when any section
is empty/unsupported. Browser smoke explicitly verifies that packages and
options are UNSUPPORTED for both simulated trims. This prevents false
completeness claims. Full dynamic option/package extraction remains pending
until source-specific page states are inspected in an authorized live test.

The pilot is not production enabled and was not deployed to QA.

## 2026-12-03 — MMV Agent identity leads (non-persisting)

Added `configurator-mmv-leads.ts` as an intermediate handoff for newly
discovered trim labels. It uses the existing `MmvDiscoveryIdentity` shape
with unknown powertrain discriminator fields left null and preserves source
URL, original commercial trim label and a model year only when actually
observed. Every lead remains marked as requiring MMV resolution and
cannot create a products row. Peugeot's commercial "26/27" label does not
justify inventing the MY; exact model-year resolution must be performed
by the existing MY/FIPE/MMV workflow. The Spec Agent handoff still requires
an explicit, previously resolved productId and MY. No MMV writer, FIPE agent,
or auto-activation is wired into this pure lead projection.

## 2026-12-03 — Restricted live-worker preparation

`configurator-live-runner.ts` now registers the two official pilot URLs
with explicit per-source access policies, both initially disabled.
`runConfiguredConfiguratorPilot` checks source authorization **before**
calling the injected browser launcher, preventing network access by
unapproved sources. `launchRestrictedPlaywright` uses a separately
installed Playwright worker module, a headless browser, service worker
blocking, GET/HEAD-only requests, a cap of 150 requests and exact
allowlisted HTTPS hostnames. All other requests are aborted. Browser
and context lifecycle stay server-side; the public web app cannot
invoke this worker. Tests assert Jeep/Peugeot are blocked before launch.

This is **not authorization** for automated crawling of either site.
The worker is intentionally not enabled for live Jeep/Peugeot execution.
A real pilot still requires a reviewed source access policy, a pinned
worker runtime installation, verification of site selectors and then
an explicitly scoped read-only QA run with no catalog writes. Option
and package capture remain unsupported and must not be silently enabled.

## 2026-12-03 — Actual official-source pilot / HTTP 403 result

One-time, strictly bounded Playwright Chromium navigation against the
manufacturer's official Jeep Compass MY2027 and Peugeot 208 configurator
pages was executed in GitHub Actions run 47193695249. Both main documents
returned **HTTP 403** to that runner, with no readable page text. The
pilot obtained **zero** new specs using live Playwright and performed
**zero** writes. Request routing was limited to the named HTTPS hosts and
GET/HEAD operations, with no CAPTCHA circumvention, login, retries to
avoid controls or external asset allowlisting. A green job in this
diagnostic run means the script finished collecting a failure report,
**not** that the live extraction passed. The pilot script was then
updated to emit the accurate ACCESS_DENIED_HTTP_403 status and a nonzero
exit code for future blocked attempts. The browser port now rejects
HTTP error responses before attempting to interpret missing version
headings; an explicit regression test covers this case.

Independent official public sources were accessible through normal
public-source retrieval on 2026-12-03:
- Jeep Compass MY2027 Sport Flex configurator:
  https://www.jeep.com.br/compass/monte.html?mvs=675CA21
  Public content lists 2027 Sport Flex, Longitude Flex, Longitude Night
  Eagle MHEV, Série S MHEV and Blackhawk Hurricane Flex; the default
  Sport Flex state lists equipment but the summary's natural language
  also mentions "Sport T270", an inconsistent label requiring identity
  validation rather than blind trust in the summary.
- Official Jeep Compass Sport Flex MY2027 technical sheet:
  https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/sport-flex-my27.pdf
  Manufacturer facts include 176 cv maximum power, 270 Nm torque,
  4,404 mm length, and explicit optional Pack Tech / Pack Premium.
- Peugeot 208 public configurator:
  https://www.peugeot.com.br/gama/peugeot-208/monte.html
  A selected GT 26/27 state may report no standard equipment on the
  default page, while a version-specific official public URL contains
  a populated equipment section. An empty default view is UNKNOWN,
  not proof the vehicle lacks standard equipment.

A small set of these real **publicly verified technical facts** is used
as a deterministic regression fixture in
`configurator-public-source-regression.test.ts`. The fixture is not
misrepresented as a live Chromium extraction and it uses no external
network in CI. It exercises the real Sprint 27 reconciliation kernel,
including power/torque and equipment. A newly found problem is that
the configurator's visible "Itens de Série" list can include a line
qualified by "obrigatório S-Design": conditional equipment must be
marked UNKNOWN/needs review rather than promoted to standard. A
"MODEL YEAR 2027" row is identity metadata, not an equipment spec;
the browser adapter now excludes it from emitted observations.

Result: public official-source analysis succeeded; live Chromium
configurator automation from the GitHub runner was rejected by the
source HTTP layer. The latter remains a real access dependency.
Neither the alternate sources nor the fixture authorize MMV creation,
product_specs writes or automatic approval.

## 2026-12-03 — Explicit model-year guard from real Peugeot PDF

The official Peugeot 208 technical sheet at
https://www.peugeot.com.br/content/dam/peugeot/ficha-tecnica/208-my26/fichas-tecnicas-208-my26.pdf
is explicitly organized as MY26 (including Style, Active, Allure and GT
pages). The live public Peugeot configurator uses commercial 26/27 labels;
neither equivalence of version list nor MY2027 identity can be assumed.
Added `source-model-year-evidence.ts` to detect explicit model-year
labels (`MY26`, `MY2027`, `MODEL YEAR 2027`), reject conflicting or
wrong-MY source candidates and leave unlabeled `26/27` unresolved.
Tests ensure MY26 PDF cannot be silently used for an assumed MY2027
target while the Jeep Sport Flex MY27 PDF is compatible with 2027.
These are strict metadata gates for future PDF-to-Spec Agent import
workflows; they are not a new source scraper and do not create MMVs.

## 2026-12-04 — Local Chrome 158 / Playwright Core 1.63 diagnostic

The owner ran a **read-only, headed local Chrome test** and supplied the findings:
- Main document HTTP **200**, final URL
  `https://www.jeep.com.br/compass/monte.html?mvs=675CA21#versao`.
- Sport Flex 2027 and Longitude Flex 2027 cards were visible; titles are
  `<p>` elements inside `.car-details-card`.
- The Sport click did not complete because the visible
  `[data-testid="geolocation-form"]` intercepted pointer events.
  Longitude was not attempted and **zero items** were extracted.
- "Não foram encontrados itens de série para a versão selecionada" was
  shown **before a confirmed version selection**. This is an unknown
  preselection state, not evidence that the vehicle has no equipment.
- No HTTP 403 was observed in the normal local Chrome session. This
  differs from the 403 responses received by the GitHub Actions browser.

**Implementation response:** the browser port now detects a *visible*
geolocation form immediately before clicking any trim, immediately after
the click, and when capturing equipment. It returns the explicit
`CONFIGURATOR_GEOLOCATION_ACTION_REQUIRED` condition; it does not
force-click, dismiss the form, enter a made-up location, or treat the
unselected page as a valid equipment source. Deterministic tests cover
the blocked click and lack of preselection evidence.

**Next permitted local test:** the operator may complete the genuine
geolocation step manually in the temporary headed Chrome session if
comfortable; then rerun the normal non-forced selection for Sport and
Longitude, confirm each trim in the summary and capture only attributable
equipment with URL provenance. Do not reuse personal Chrome profiles or
cookies or commit local diagnostic files.

The local checkout was on `sprint-26-agent-ux-control-center` at
`a85e468`, with untracked `Product Price Tool V.76.xlsm` and
`artifacts/`. Preserve them; the PR #33 work stays on
`feature/s27-configurator-evidence-foundation` and should not be
checked out over local untracked work without a safe separate worktree.

## 2026-12-04 — São Paulo real configurator navigation and equipment race

The owner completed the local Chrome 158 headed pilot with `pt-BR`,
`America/Sao_Paulo` and a temporary browser context. The Jeep location
dialog accepted **Cidade: São Paulo** followed by **TROCAR**; the modal
closed and the page displayed **SÃO PAULO**. The main document was HTTP
200. Two Jeep Compass MY2027 trims were selected and confirmed by their
summary: Sport Flex and Longitude Flex. A bounded sample of 10 visible
equipment labels per version was collected with nonempty text and URL
provenance; examples from Sport: 8.4-inch multimedia, dual-zone climate,
176-cv Turbo Flex. Longitude examples: 10.1-inch multimedia, adaptive
cruise and park assist. Vehicle price was reported as `VALOR INDISPONÍVEL
NO MOMENTO`; no MSRP should be invented. No source or QA writes.

**Critical race discovered:** immediately after selecting Longitude, its
summary could already display Longitude while equipment still belonged
to Sport. The local diagnostic used a 3-second delay to obtain distinct
lists (only 2 shared labels among the two 10-item samples). This delay
is not a reliable production synchronization rule.

**Code hardening:** the port now preferentially clicks the verified
`.car-details-card` (version title inside `<p>`), captures the
pre-click equipment fingerprint, then waits for a *changed, nonempty*
equipment list and two further stable reads separated by 250ms while
revalidating the selected-trim summary. If equipment never changes or
stabilizes within the bounded deadline, the adapter fails closed with
`CONFIGURATOR_EQUIPMENT_NOT_REFRESHED`, rather than misattributing a
stale list to the new MMV. Deterministic regression reproduces a
summary-first/list-later update. This is still heuristic refresh
validation; actual network/component settlement markers can improve
confidence if the site's structure becomes available.

The original local evidence JSON path is in the user's Windows TEMP
directory and was **not available** in this GitHub execution context.
Only the user's reported sample metrics and examples were recorded; the
20 raw items were not imported, reviewed or canonicalized. Prices,
packages and option coverage remain unverified; the PR stays draft.

## 2026-12-04 — Full Longitude equipment list and composite hints

The owner provided the **complete visible Longitude Flex MY2027 equipment section**
from the Jeep configurator in São Paulo: **53 lines, including one
`MODEL YEAR 2027` identity label and 52 equipment descriptions**.
The previous local pilot's 10 items per version were an explicit
diagnostic sample limit, not an actual coverage result or product cap.

`configurator-longitude-full-equipment.test.ts` preserves the original
53 labels as user-supplied regression evidence and verifies that the
extraction parser returns all 53 lines, with 52 equipment candidates
after removing the MY metadata. It specifically preserves both
`Comutação automática dos faróis` and `Acendimento automático dos faróis`
as separate observed labels until approved canonical alias rules can
resolve possible equivalence. No silent truncation or auto-deduplication.

`configurator-equipment-components.ts` adds a conservative *hint-only*
decomposition of a few compound descriptions (e.g. 18-inch alloy
wheels and 225/55 tires, six airbags and their types, screen diagonal,
and transmission gears). Every hint retains the original label and
is marked `CANDIDATE_REQUIRES_CANONICAL_MATCH`; the function does not
write canonical specs or learn aliases globally. It can feed the
existing Spec Agent review/dictionary workflow after canonical
matching is integrated.

The browser adapter's minimum post-click settlement was increased to
three seconds in response to the actual Longitude summary/list race.
This is a bounded minimum, not an alternative to the equipment-change
and stable-read checks. Whole-page equipment count remains uncapped
except for the existing bounded overall observation budget (default
1,500 items per run). Source-specific packaging/options remain
UNSUPPORTED and no product_specs records were created.

**Handoff wiring:** `handoffConfiguratorToSpecAgent27` now includes
`componentHints` alongside its existing raw `SpecDocument27`,
`skipped` and blocked-application flags. These component hints are
produced for recognized compound labels after MMV identity validation;
they are informational review candidates and never write the catalog.
The original manufacturer's raw observation remains intact.

## 2026-12-04 — Full local capture handoff contract, QA catalog preview

Added `configurator-complete-capture.ts` and
`complete-capture-cli.ts` to accept a versioned
`configurator-full-capture-v1` JSON batch with up to 10 resolved
version observations. Each includes city, exact brand/model/trim/MY,
manufacturer URL and observed timestamp, complete untruncated
equipmentLabels, and explicit confirmations of trim identity and
equipment-list refresh. The offline CLI only reads the given input
JSON and writes a **new** report JSON file (never overwrites the
input). It does not connect to Supabase or call paid AI.

**Local Codex execution contract:**
1. Keep using isolated Chrome headed with São Paulo in the official
   City selector; do not force-click or supply arbitrary postal codes.
2. For each selected version, confirm the "Seu carro" identity and
   observe equipment-list change/stability before marking either
   capture confirmation true.
3. Extract **all** visible entries from "Itens de Série" with no
   `slice(0,10)`. If the section is virtualized, iterate until the
   complete actual list is observed; if completeness cannot be proved,
   leave confirmations false.
4. Write a new JSON document of the form:
```json
{
  "schemaVersion": "configurator-full-capture-v1",
  "captures": [
    {
      "identity": {
        "brand": "Jeep",
        "model": "Compass",
        "version": "COMPASS LONGITUDE FLEX 2027",
        "modelYear": 2027,
        "market": "BR"
      },
      "sourceUrl": "https://www.jeep.com.br/compass/monte.html?mvs=675CA21#versao",
      "observedAt": "2026-12-04T12:00:00Z",
      "equipmentLabels": ["Entire actual list; no sampling"],
      "selectedTrimConfirmed": true,
      "equipmentRefreshConfirmed": true,
      "locationCity": "São Paulo",
      "vehiclePriceText": "VALOR INDISPONÍVEL NO MOMENTO"
    }
  ]
}
```
5. Validate offline with
   `pnpm --filter @compra-car/agents exec tsx configurator/complete-capture-cli.ts input.json report.json`,
   using an environment with the Sprint 27 branch, with no local
   branch reset, no deletion of untracked files, and no QA writes.
   Because the user's default local checkout was still on Sprint 26,
   a separate checkout/worktree or a local temporary script matching
   this exact JSON contract is safer than altering that checkout.

The report preserves raw manufacturer labels, excludes MY metadata
from equipment observations, keeps unknown values in review, records
unavailable MSRP as null, and projects explicit compound-spec
hints without writing canonical specs.

A **read-only QA catalog inspection** found 321 existing `specs`
rows, including numeric `CO_0017` (digital cluster), `CO_0019`
(multimedia), `EX_0002` (wheel diameter), and binary `SF_0043`
(rain sensor). Matching semantics matter: "Sensor de chuva" does
not automatically equal the longer catalog description. The new
`configurator-catalog-preview.ts` accepts the current catalog and
already-confirmed, appropriately scoped aliases to produce an
explicit dry-run classification (exact label, confirmed alias,
ambiguous, unmatched or source review). It cannot create aliases
or canonical records. Numeric component hints are not treated as
approved spec mappings. The six confirmed `spec_field_aliases`
currently found in QA have not been implicitly applied across
unverified scopes.

**Important:** This first complete-capture contract only represents
the equipment section; packages/options/technical PDF enrichment
remain separate coverage dimensions. The first iteration does not
mark an MMV 100% complete just because all visible equipment labels
were captured.

## 2026-12-04 — Browser Worker isolado

Consulte [execução, cobertura e contratos do Browser Worker](S27_BROWSER_WORKER.md).
