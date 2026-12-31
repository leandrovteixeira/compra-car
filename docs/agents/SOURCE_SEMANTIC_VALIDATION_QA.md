# Source semantic validation — QA

Source identities carry a versioned section and temporal evidence contract. Main content, references, commercial conditions and footers are separated. Historical MY, expired campaigns and historical publications cannot establish a new commercial identity. Collection time is not a launch date.

The existing Worker evaluates source evidence before creating findings and revalidates frozen receipts. Exact commercial identities are compared with active and inactive MMVs/products; a historical match requires reintroduction/canonical-link review, never a guessed merge. PHEV34 and PHEV35 remain distinct.

Migration 20261231180711 adds service-only read/verification functions, a generic insertion prerequisite and a source prerequisite in the existing reconciled review contract. It never edits historical findings or decisions. Existing decided/archived cases retain their disposition. Catalog, pricing, policy 701, finance and Planner V2 M3 are not migrated by this change.

Single-identity article/section/tab panels bind sibling MY/period paragraphs to their heading. Mixed-identity periods remain unverified; conditions are never borrowed between versions. Scope aggregation and nesting are bounded, and scope text is not duplicated across persisted section records.

Structured MY remains attached to the exact identity, including otherwise undated duplicate mentions. Conflicting scoped year observations require further evidence.

Validation before deployment: 37 core regression tests, seven handoff tests, seven isolated Postgres scenarios and Worker typecheck passed. Global repository checks retain baseline failures; operational QA receipts and the complete multibrand audit are recorded in the task's QA workspace. No manual paid job is used for validation.

Rollback: restore the previous Worker deployment while retaining the database source guard. Removing the guard restores the original defect and requires separate authorization. No decision or catalog rollback is part of this fix.
