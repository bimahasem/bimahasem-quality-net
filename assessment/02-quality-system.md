# Quality System & Workflow Gate (`02-quality-system.md`)

**Purpose:** This document describes the two-part quality net that keeps the systemic defects found in [`01-audit.md`](01-audit.md) from reaching production silently, and records the red-to-green transition produced by fixing `AUD-01`, `AUD-02`, and `AUD-03`.

---

## 1. Overview: Two-Part Quality Net

Quality is enforced at two distinct checkpoints:

1. **Workflow Gate — Definition of Ready (`.github/scripts/check_pr_ready.rb` + `.github/pull_request_template.md`)**  
   Blocks any Pull Request targeting `main` before merge if required upstream inputs are missing or empty:
   - Descriptive PR title (rejects `WIP`, `Draft`, `Test`, `Update`, and titles under 10 characters).
   - `## Linked Spec / PRD` referencing a PRD section, specification, or audit ID (`AUD-*`).
   - `## Acceptance Criteria` containing verifiable `Given / When / Then` wording.
   - `## Solution & Design Plan` explaining the architectural approach (minimum 20 characters).
   - Test-presence rule: any change under `api/app/`, `api/config/routes.rb`, `api/db/migrate/`, or `web/src/` must be accompanied by test changes in `api/spec/` or `web/src/*.test.*`.

2. **Automated Code & Contract Net (`.github/workflows/quality-gate.yml`)**  
   Runs on every push and every Pull Request to `main`:
   - **Backend RSpec Security & Integrity Net:** boots an isolated PostgreSQL 15 service, creates the `ai_interview` schema, loads `schema.rb`, and runs the regression suite in `api/spec/`.
   - **Frontend Typecheck & Build Net:** installs Node dependencies (`npm ci`) and verifies TypeScript/Vite compilation (`npm run build`) in `web/`.

---

## 2. How to Run the Quality Net

### In CI (GitHub Actions)

Triggered automatically on every `push` to `main` and every `pull_request` targeting `main` via `.github/workflows/quality-gate.yml`.

### Locally

**1. Backend Security & Integrity Specs (`api/`)**

```bash
cd api

# test database must exist; create the ai_interview schema, then load it
PGPASSWORD=<password> psql -h localhost -U postgres -d example_test \
  -c "CREATE SCHEMA IF NOT EXISTS ai_interview;"

RAILS_ENV=test bundle exec rails db:schema:load
bundle exec rspec --format documentation
```

**2. Frontend Build & Typecheck (`web/`)**

```bash
cd web
npm ci
npm run build
```

**3. PR Workflow Gate (dry run)**

```bash
ruby .github/scripts/check_pr_ready.rb
```

---

## 3. What Each Check Protects vs. Deliberately Does Not Cover

| Check / Gate | Failure Class Protected | Deliberately Excluded (Out of Scope) |
| :--- | :--- | :--- |
| **Definition of Ready Gate** (`.github/scripts/check_pr_ready.rb`) | Prevents changes that merge with no spec, no acceptance criteria, no design plan, or no tests. | Does not validate prose quality beyond structural presence and the `Given / When / Then` keywords. |
| **`session_invite_url_spec.rb`** (`AUD-01`) | Protects the `API ↔ Web` invite-link seam: `Session#invite_url` uses `FRONTEND_URL` (default `http://localhost:5173`) instead of the API port `3001`. | Does not run a headless browser to test WebRTC/audio permissions on the frontend page. |
| **`tenant_isolation_spec.rb`** (`AUD-02`) | Protects cross-organization boundaries on portfolio export, Fit/Gap lookup, and assessor skill-score override, verifying `404 Not Found` across tenants. | Does not cover upstream shared-JWT user provisioning (`SPEC-01`). |
| **`generator_confidence_spec.rb`** (`AUD-03`) | Protects N10 portfolio data integrity: `ai_confidence` is computed deterministically from `CoverageMap` (`probe_count` and `state`), not from raw LLM JSON. | Stubs `Gemini::HttpClient` for determinism; does not evaluate live LLM prompt phrasing quality. |
| **Frontend Typecheck & Build Net** | Catches broken TypeScript types, missing imports, and bundle build regressions in `web/`. | Does not run browser E2E flows against external third-party hosts (`httpbin.org`, `AUD-04`). |

**Known open risks intentionally outside the current fix scope:** `AUD-06` (assessment configuration snapshotting per session, `P1`), `AUD-07` (stale Fit/Gap cache invalidation on vacancy updates, `P1`), `AUD-04` (`httpbin.org` pre-flight dependency, `P2`), and `AUD-05` (empty vacancy skills / unconstrained session status transitions, `P2`) remain documented as `Remaining` in `01-audit.md` and are evaluated explicitly in `03-release-decision.md`.

---

## 4. Red-to-Green Transition Story

### 4.1 Baseline Red Run (Quality Net Added Before Fixes)

When `.github/workflows/quality-gate.yml` and `api/spec/` were committed to `main` before any application-code change, the **Backend RSpec Security & Integrity Net** failed as expected with **`7 examples, 6 failures`**:

- **`AUD-01` — 2 failures:** `Session#invite_url` used `APP_BASE_URL` (`http://localhost:3001`), routing candidates to the API server.
- **`AUD-02` — 3 failures:** `PortfoliosController` and `PortfolioSkillsController` queried records without tenant scoping, returning `200 OK` and creating cross-tenant `AssessorOverride` rows.
- **`AUD-03` — 1 failure:** `Portfolios::Generator` persisted raw LLM `confidence` strings (for example `high` on a single-probe `initiated` skill).

### 4.2 Root-Cause Fixes Applied Without Weakening Specs

- **`AUD-01`:** `Session#invite_url` (`api/app/models/session.rb`) now reads `ENV.fetch('FRONTEND_URL', 'http://localhost:5173')` with trailing-slash normalization, and the deployment samples were aligned (`application.yml.sample`, `k8s/configmap.yaml`, `api/README.md`).
- **`AUD-02`:** `Portfolio.for_tenant(tenant_id)` joins `sessions.tenant_id` (`api/app/models/portfolio.rb`), and `PortfoliosController` / `PortfolioSkillsController` now use tenant-scoped lookups so cross-tenant IDs resolve as `404 Not Found`.
- **`AUD-03`:** `Portfolios::Generator` (`api/app/services/portfolios/generator.rb`) no longer trusts the raw LLM confidence value; a deterministic `confidence_for` calculation backed by `CoverageMap` is used instead (`covered` + `probe_count >= 3` → `high`; `partial` or `probe_count == 2` → `medium`; otherwise `low`).

### 4.3 Verified Green Run

With zero modifications to `api/spec/` or `.github/`, re-running the suite flipped the pipeline from **`7 examples, 6 failures` (Red)** to **`7 examples, 0 failures` (Green)**.

---

## 5. Quality-Net Design Principles

1. **Specs and gates are the contract; code must move to them.** Red specs are written first, and they only become green by fixing application code — never by deleting or weakening assertions.
2. **The net is intentionally narrow and fast.** It targets security and data-integrity seams (`AUD-01`, `AUD-02`, `AUD-03`) and build correctness, not end-to-end browser behavior.
3. **Known risks stay visible.** Findings outside the current fix scope remain `Remaining` in `01-audit.md` and are carried into `03-release-decision.md` rather than disappearing from the record.
