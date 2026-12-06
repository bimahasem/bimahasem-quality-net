# Release Readiness Decision — `v1.0.0` (`03-release-decision.md`)

## Executive Summary (For Engineering & Non-Engineering Stakeholders)

- **Release Version:** `v1.0.0`
- **Release Gate Verdict:** **`BLOCKED` — DO NOT SHIP TO GENERAL PRODUCTION**
- **Plain-Language Status:** Although all automated code and build checks for `AUD-01`, `AUD-02`, and `AUD-03` pass (`7 examples, 0 failures`), **`v1.0.0` is blocked from general client release** because two known `P1 Major` data-integrity defects (`AUD-06` and `AUD-07`) remain open and can silently corrupt interview evaluation criteria or Fit/Gap hiring recommendations.

---

## 1. What the Release Gate Checked

When tag `v1.0.0` is pushed, `.github/workflows/release-gate.yml` executes three automated checks tied directly to the release tag:

1. **Backend RSpec Security & Integrity Net (`api/spec/`):**  
   Verifies `AUD-01` (candidate invite URL origin), `AUD-02` (cross-tenant isolation across export, Fit/Gap, and skill overrides), and `AUD-03` (deterministic `CoverageMap`-backed confidence scoring) against PostgreSQL 15.
2. **Frontend Typecheck & Build Net (`web/`):**  
   Verifies dependency integrity (`npm ci`) and TypeScript/Vite production bundle compilation (`npm run build`).
3. **Release Readiness Gate (`.github/scripts/check_release_ready.rb`):**  
   Verifies that `RELEASE_NOTES.md` and `assessment/03-release-decision.md` exist, and scans `assessment/01-audit.md` for any unresolved `P0 Blocker` or `P1 Major` findings still marked `Remaining`.

---

## 2. What the Gate Found

| Check / Audit Item | Severity | Gate Result | Evidence |
| :--- | :--- | :--- | :--- |
| `Backend RSpec Security & Integrity Net` | Automated Suite | **PASSED** | `7 examples, 0 failures` (`AUD-01`, `AUD-02`, `AUD-03` verified green) |
| `Frontend Typecheck & Build Net` | Automated Suite | **PASSED** | `tsc && vite build` succeeded cleanly |
| `AUD-01` — Candidate invite URL origin | `P0 Blocker` | **FIXED** | Resolved in `api/app/models/session.rb`; covered by `session_invite_url_spec.rb` |
| `AUD-02` — Cross-tenant portfolio/FitGap isolation | `P1 Major` | **FIXED** | Resolved via `Portfolio.for_tenant`; covered by `tenant_isolation_spec.rb` |
| `AUD-03` — Deterministic N10 confidence scoring | `P1 Major` | **FIXED** | Resolved in `Portfolios::Generator`; covered by `generator_confidence_spec.rb` |
| `AUD-06` — Missing per-session assessment snapshot (`cfg-001`) | `P1 Major` | **BLOCKED (`Remaining`)** | Sessions read live mutable `session.assessment` across 6 backend services/channels |
| `AUD-07` — Stale Fit/Gap cache on vacancy update | `P1 Major` | **BLOCKED (`Remaining`)** | `VacanciesController#update` does not invalidate existing `FitGapReport` rows |
| `SPEC-04` — Tenant Assessor provisioning ambiguity | `P1 Major` | **BLOCKED (`Remaining`)** | Upstream shared-JWT user provisioning lacks formal PRD acceptance criteria |
| `AUD-04`, `AUD-05`, `SPEC-01..03` | `P2 Minor` | **DEFERRED (`Remaining`)** | Non-blocking minor/spec items documented in `01-audit.md` |

---

## 3. Recommendation & Risk Ownership

### Primary Recommendation: Hold Release (`BLOCKED`) Until `v1.1.0`
1. **Do not deploy `v1.0.0` to multi-tenant production.**
2. Prioritise `AUD-06` (immutable assessment snapshot JSONB on `sessions`) and `AUD-07` (staleness detection / regeneration when `vacancy.updated_at > fit_gap_report.created_at`) for `v1.1.0`, accompanied by red-to-green RSpec coverage.
3. Once `AUD-06` and `AUD-07` are marked `Fixed` in `assessment/01-audit.md` and `SPEC-04` is signed off, re-running the reusable release gate on tag `v1.1.0` will automatically transition the release status from `BLOCKED` to `RELEASABLE`.

### Conditional Pilot Exception (Only If Immediate Controlled Demo Is Required)
If stakeholders require deploying `v1.0.0` to a **single-tenant, controlled pilot** before `v1.1.0`, shipping requires **formal written risk acceptance** and adherence to mandatory operational guardrails:
- **Named Risk Owner:** **Engineering Lead & Product Owner** (joint sign-off required prior to deployment).
- **Mandatory Operational Mitigations:**
  1. **Freeze Assessment Edits (`AUD-06` mitigation):** Operators must not edit an `Assessment`'s prompt, skills, anchors, or time limit once any candidate session has been created from it; create a new `Assessment` version instead.
  2. **Manual Fit/Gap Regeneration (`AUD-07` mitigation):** Whenever a `Vacancy`'s required skills or `expected_level` values are modified, operators must discard and regenerate all existing `FitGapReport` records for that vacancy.