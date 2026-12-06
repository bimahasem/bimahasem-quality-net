# Release Notes — v1.0.0

**Release Tag:** `v1.0.0`  
**Release Gate Status:** `BLOCKED` (Pending remediation of open `P1 Major` data-integrity findings `AUD-06` and `AUD-07`)

---

## 1. What This Version Claims to Deliver

`v1.0.0` delivers root-cause fixes for the highest-severity production blocker (`P0`) and two `P1` security/integrity defects identified in `assessment/01-audit.md`, backed by an automated quality net and Pull Request workflow gate:

- **Candidate Invite URL Seam Fix (`AUD-01` — `P0 Blocker`, `Fixed`):**  
  Updated `Session#invite_url` (`api/app/models/session.rb`) to generate candidate links using `FRONTEND_URL` (defaulting to `http://localhost:5173`) instead of the backend API port (`3001`), restoring candidate access to interview sessions.
- **Multi-Tenant Portfolio & Fit/Gap Isolation (`AUD-02` — `P1 Major`, `Fixed`):**  
  Enforced tenant scoping (`Portfolio.for_tenant`) across portfolio exports, Fit/Gap report retrieval, and assessor skill score overrides (`PortfoliosController`, `PortfolioSkillsController`), blocking cross-organization reads and writes with `404 Not Found`.
- **Deterministic N10 Confidence Scoring (`AUD-03` — `P1 Major`, `Fixed`):**  
  Replaced raw LLM confidence persistence in `Portfolios::Generator` (`api/app/services/portfolios/generator.rb`) with deterministic calculation derived from `CoverageMap` (`probe_count` and `state`).
- **Automated Quality Net & Workflow Gate (`02-quality-system.md`):**  
  Added `.github/pull_request_template.md`, `.github/scripts/check_pr_ready.rb` (`Definition of Ready Gate`), `.github/workflows/quality-gate.yml` (`Backend RSpec Security & Integrity Net` with `7 examples, 0 failures`, plus `Frontend Typecheck & Build Net`), and tag-triggered release gating (`.github/workflows/release-gate.yml`).

---

## 2. Known Limitations & Unresolved Risks (`Remaining`)

The following audit findings remain intentionally unresolved in `v1.0.0` and prevent unconditional production release:

- **`AUD-06` (`P1 Major` — `Remaining`):** Active sessions read live mutable `Assessment` records rather than an immutable per-session configuration snapshot (`cfg-001`), risking mid-interview prompt, rubric, or time-limit drift if an assessment is edited while sessions exist.
- **`AUD-07` (`P1 Major` — `Remaining`):** Cached `FitGapReport` records are not invalidated or marked stale when a `Vacancy`'s required skills or `expected_level` values are updated.
- **`SPEC-04` (`P1 Major` — `Remaining`):** Tenant Assessor account provisioning relies on upstream shared-JWT claims without a formal user-provisioning specification.
- **`AUD-04` & `AUD-05` (`P2 Minor` — `Remaining`):** Pre-flight network check relies on external `httpbin.org` without minimum bandwidth threshold guidance (`AUD-04`), and vacancies allow zero skills with unconstrained session status transitions (`AUD-05`).