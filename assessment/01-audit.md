# Platform Quality & Risk Audit (`01-audit.md`)

**Status:** Initial audit complete (all findings intentionally left `Remaining` so the Stage 2 quality net catches `AUD-01..03` red before fixing in Stage 3; `AUD-06` and `AUD-07` were added as an addendum after cross-checking `docs/PRD-01.md` and `docs/PRD-02.md` against `api/`).  
**Audit Method:** Live end-to-end testing in the browser with DevTools (`API :3001`, `Web :5173`), followed by static code and database schema inspection (`api/db/schema.rb`) against `docs/PRD-01.md` and `docs/PRD-02.md` for downstream modules blocked in the UI by `AUD-01` (`P0`).

---

## Ship / Do-Not-Ship Decision

**Current Call: `DO-NOT-SHIP`**

This platform is not safe to put in front of a client right now. A hard `P0` seam bug blocks candidates from opening their interview link at all, while four `P1` backend defects expose cross-tenant data, persist unverified AI confidence scores, run interviews against mutable assessment configurations instead of a point-in-time snapshot, and serve Fit/Gap reports that no longer match updated vacancy requirements.

**Release Gates (Must Pass Before Shipping):**
1. Fix `invite_url` (`AUD-01`) so candidate invite links point to the web frontend (`FRONTEND_URL` / `http://localhost:5173`) instead of the backend API port (`3001`).
2. Enforce tenant isolation across `Portfolio`, `PortfolioSkill`, and `FitGapReport` (`AUD-02`).
3. Compute N10 `confidence` deterministically in the backend from `CoverageMap` data rather than trusting raw LLM output (`AUD-03`).
4. Snapshot the assessment configuration per session so prompts, skills, anchors, and time limits cannot change mid-interview or retroactively during N10 grading (`AUD-06`).
5. Invalidate or regenerate cached Fit/Gap reports whenever the underlying vacancy requirements or assessor overrides change (`AUD-07`).

---

## Systemic Patterns Behind the Findings

Rather than isolated one-off mistakes, these findings stem from four recurring engineering habits in the codebase:

1. **Business rules live in AI prompts or UI assumptions instead of being enforced on write:**  
   *This class of bug recurs because* the backend trusts raw LLM JSON output or client payloads without deterministic validation before saving to Postgres (`AUD-03`, `AUD-05`). There is a sharp contrast between `N7` (`StateEngine`), which enforces transition rules in backend code, and `N10` (`Portfolios::Generator`), which persists raw LLM strings unchecked.
2. **Multi-tenant isolation is applied manually per model instead of across data hierarchies:**  
   *This class of bug recurs because* `include TenantScoped` was added only to top-level models (`Assessment`, `Vacancy`, `Session`). Downstream child models (`Portfolio`, `FitGapReport`) that omit the concern—and controllers calling `.find(params[:id])` directly—end up exposed across organizations (`AUD-02`).
3. **Cross-service seams (`api/` ↔ `web/`) and schema changes ship without PRD updates or contract checks:**  
   *This class of bug recurs because* there are no integration checks verifying URLs or contracts between the API and web services, and new database migrations were added without updating PRDs or acceptance criteria (`AUD-01`, `AUD-04`, `SPEC-01..04`).
4. **Per-session execution reads live mutable parents, and derived caches lack freshness invalidation:**  
   *This class of bug recurs because* `Session` holds only a foreign key to the mutable `Assessment` (`AUD-06`) and `FitGapReport` checks no staleness signal against `Vacancy#updated_at` (`AUD-07`). Both look correct at creation time and silently drift afterward.

---

## Part A: Implementation & Integrity Risks (`Built Wrong`)

> *Ordering note: Findings are ordered strictly by severity (`P0 Blocker` → `P1 Major` → `P2 Minor`). Finding IDs (`AUD-01..07`) remain fixed so red CI specs, PR gates, and commit messages stay consistent.*

### [AUD-01] Candidate Invite Link Points to Backend API Port (`3001`) Instead of Web App (`5173`)
- **Severity:** `P0 Blocker`
- **Category:** `Built Wrong` (breaks the candidate invite entry flow defined in `PRD-02.md`)
- **Impact:** Candidates opening their invite link hit a Rails `Routing Error` on the API server, making it impossible to start any interview session.
- **Repro Steps & Evidence:**
  1. Log in as an Assessor at `http://localhost:5173/login`, create an assessment, and click **Invite Candidate**.
  2. Copy the generated `invite_url` and open it in a new browser tab.
  3. The browser navigates to `http://localhost:3001/interview/<token>` (API server) and returns a `Routing Error` instead of loading the web app on port `5173`.
  4. **Code Evidence:** In `api/app/models/session.rb` (line 28), `invite_url` builds the link using the API host/port (`3001`) rather than the frontend URL (`5173`).
- **Status:** `Remaining`

---

### [AUD-02] Cross-Organization Data Exposure & Mutation (`Tenant Isolation Bypass`)
- **Severity:** `P1 Major` (Security & Data Integrity)
- **Category:** `Built Wrong` (violates multi-tenant data isolation between client organizations)
- **Impact:** An Assessor from Organization A who knows or guesses a numeric ID can read interview portfolios, trigger Fit/Gap reports, or override skill scores belonging to Organization B.
- **Repro Steps & Evidence:**
  1. Because the post-invite UI path is blocked by `AUD-01`, verification was performed by inspecting backend models and controllers.
  2. `Assessment`, `Vacancy`, and `Session` include `TenantScoped` (`api/app/models/concerns/tenant_scoped.rb`, lines 13–31), whereas `Portfolio` (`api/app/models/portfolio.rb`, lines 3–10) and `FitGapReport` (`api/app/models/fit_gap_report.rb`, lines 3–8) do not.
  3. **Code Evidence:** `PortfoliosController` (`api/app/controllers/api/v1/portfolios_controller.rb`, lines 81–110) and `PortfolioSkillsController` (`api/app/controllers/api/v1/portfolio_skills_controller.rb`, lines 49–52) call `.find(params[:id])` directly without scoping to the active tenant.
- **Status:** `Remaining`

---

### [AUD-03] N10 Assessment `confidence` Score Persisted Raw from LLM Without Deterministic Calculation
- **Severity:** `P1 Major` (Data Integrity)
- **Category:** `Built Wrong` (violates the deterministic confidence rules in `PRD-01.md` Section 5)
- **Impact:** Candidate reports can display `confidence: high` even when `probe_count < 3` or skill status is not `covered`, misleading hiring decisions.
- **Repro Steps & Evidence:**
  1. `docs/PRD-01.md` (lines 364–367) defines strict rules: `high` (`probe_count >= 3` and `covered`), `medium` (`probe_count = 2` or `partial`), `low` (`probe_count <= 1` or `initiated`).
  2. Inspect portfolio persistence logic in `api/app/services/portfolios/generator.rb` (lines 160–164).
  3. **Code Evidence:** `Portfolios::Generator` saves `ai_confidence: skill_data['confidence']` directly from the LLM JSON response without recalculating from `CoverageMap`, and `PortfolioSkill` (`api/app/models/portfolio_skill.rb`, lines 9–11) only validates inclusion in `%w[high medium low]`.
- **Status:** `Remaining`

---

### [AUD-06] Assessment Configuration Is Not Snapshotted Per Session (`cfg-001` Violation)
- **Severity:** `P1 Major` (Data Integrity)
- **Category:** `Built Wrong` (violates `docs/PRD-01.md:22` and `docs/PRD-02.md:30-38, 269-274`)
- **Impact:** Editing an assessment after a session is created or while an interview is active silently changes the live prompt, skill list, scoring anchors, and time limit mid-session or retroactively during N10 grading.
- **Repro Steps & Evidence:**
  1. `docs/PRD-01.md` (line 22) and `docs/PRD-02.md` (lines 30–38, 269–274) specify that sessions bind to an immutable configuration snapshot (`config_id: cfg-001`).
  2. `api/db/schema.rb` (lines 133–150) stores only `assessment_id` on `sessions` with no snapshot columns.
  3. **Code Evidence:** `Sessions::StartHandler` (`api/app/services/sessions/start_handler.rb:37`), `Coverage::Analyzer` (`api/app/services/coverage/analyzer.rb:22`), `Portfolios::Generator` (`api/app/services/portfolios/generator.rb:42-45`), `AudioWebSocketMiddleware` (`api/app/channels/audio_websocket_middleware.rb:105-112, 444-454`), `SessionsController#candidate_info` (`api/app/controllers/api/v1/sessions_controller.rb:149-151`), and `Coverage::MapInjector` (`api/app/services/coverage/map_injector.rb:92-96`) all read live mutable attributes from `session.assessment`.
- **Status:** `Remaining`

---

### [AUD-07] Cached Fit/Gap Reports Are Never Invalidated When a Vacancy Changes
- **Severity:** `P1 Major` (Data Integrity)
- **Category:** `Built Wrong` (derived report silently diverges from its source requirements)
- **Impact:** Assessors viewing or exporting a candidate's Fit/Gap report after updating a vacancy's required skills or `expected_level` see stale Match/Gap/Exceed results with no staleness indicator.
- **Repro Steps & Evidence:**
  1. Generate a Fit/Gap report for portfolio `P` and vacancy `V` via `POST /api/v1/portfolios/:id/fitgap`.
  2. Update `V`'s `vacancy_skills` or `expected_level` via `PUT /api/v1/vacancies/:id` (`api/app/controllers/api/v1/vacancies_controller.rb`, lines 37–44)—no invalidation touches `FitGapReport`.
  3. **Code Evidence:** `PortfoliosController` (`api/app/controllers/api/v1/portfolios_controller.rb`, lines 116–140, 212–224) returns the cached `FitGapReport` unchanged, and `web/src/pages/fitgap/FitGapReportPage.tsx` (lines 28–44) only triggers generation when the API returns `404`.
- **Status:** `Remaining`

---

### [AUD-04] Pre-Flight Check Depends on External Service (`httpbin.org`) With No Threshold Guidance
- **Severity:** `P2 Minor`
- **Category:** `Built Wrong` / Edge-Case Gap
- **Impact:** Candidates can get stuck on the pre-interview check screen and fail to enter the interview if the third-party `httpbin.org` service is slow or blocked by corporate/campus firewalls, with no explanation of the minimum required connection speed.
- **Repro Steps & Evidence:**
  1. Open a candidate interview URL directly at `http://localhost:5173/interview/<token>` while monitoring the DevTools **Network** tab.
  2. During the automated pre-flight check, the browser sends a test upload request to `https://httpbin.org/post`.
  3. When `httpbin.org` times out or responds slowly, the check flips to `Failed` without showing the minimum speed threshold required to pass.
- **Status:** `Remaining` *(Known risk; outside P0/P1 fix scope)*

---

### [AUD-05] Vacancies Can Be Saved With Zero Skills & Session Status Transitions Are Unconstrained
- **Severity:** `P2 Minor`
- **Category:** `Built Wrong` / Missing Guardrail
- **Impact:** Assessors can create empty vacancies with no target skills (producing meaningless Fit/Gap comparisons), and `Session` statuses can be moved backward via direct API calls.
- **Repro Steps & Evidence:**
  1. Inspect model validations on `Vacancy` and `Session`.
  2. **Code Evidence:** `api/app/models/vacancy.rb` (lines 8–10) does not require at least one `vacancy_skill`, and `api/app/models/session.rb` (lines 5–16) does not enforce forward-only state transitions.
- **Status:** `Remaining` *(Known risk; outside P0/P1 fix scope)*

---

## Part B: Missing or Ambiguous Specifications (`Ghost Specs`)

Behaviors and database columns present in the codebase without supporting PRD specifications or acceptance criteria are tracked here as first-class findings alongside working assumptions (ordered by severity):

## Part B: Missing or Ambiguous Specifications (`Ghost Specs`)

Behaviors and database columns present in the codebase without supporting PRD specifications or acceptance criteria are tracked here as first-class findings alongside working assumptions (ordered by severity and ID):

**[SPEC-01] Tenant Assessor Account Provisioning vs. Local `users` Login (`P1 Major`):** *Impact:* Production Assessor onboarding and tenant identity boundaries lack specification, forcing reliance on unverified upstream JWT assumptions or a local `users` table without `tenant_id`. *Evidence:* The PRDs do not specify how tenant organizations create or manage Assessor accounts in production; migration `20260320000001_create_ai_interview_users.rb` adds a local `users` table (without `tenant_id`) and `/api/v1/auth/login` restricted to `role == 'admin'` (`api/app/controllers/api/v1/authentication_controller.rb`, lines 12–20) with no seeded user in `api/db/seeds.rb`. *Working assumption:* production Assessor provisioning per tenant is handled upstream via shared JWT until specified otherwise, while local login remains strictly for local/CI admin testing. (`Status: Remaining`)

**[SPEC-02] `10`-Minute Assessment Duration Option (`P2 Minor`):** *Impact:* Assessors can select an undocumented `10`-minute duration that may be too short to meet the `probe_count >= 2` coverage rule across multi-skill assessments. *Evidence:* `docs/PRD-01.md` and `docs/PRD-02.md` only mention standard durations (e.g., `45` minutes); a `10`-minute option was added via migration `20260411000000_add_10_min_to_time_limit_options.rb` (`api/app/models/assessment.rb`, lines 9–14) without adjusting the `probe_count >= 2` coverage rule (`PRD-01.md` Section 4). *Working assumption:* keep the `10`-minute option for quick-screening use cases while preserving existing coverage rules. (`Status: Remaining`)

**[SPEC-03] Multi-Language Assessment Field (`language`) (`P2 Minor`):** *Impact:* Assessments expose a `language` selector with no defined list of supported locales, prompt localization rules, or evaluation criteria. *Evidence:* Added via migration `20260323032702_add_language_to_assessments.rb` (default `'en'`) with no supported language list or test scenarios in the PRDs. *Working assumption:* keep `'en'` as the primary testing baseline and retain the configured language options in the form without expanding into a multi-locale test matrix until defined in a PRD. (`Status: Remaining`)

**[SPEC-04] Multi-Candidate Invite Flow (`+ Invite Candidate`) & Optional `candidate_name` (`P2 Minor`):** *Impact:* Assessment setup separates template creation from per-candidate session creation, diverging from the single-link wireframe in `PRD-02.md`. *Evidence:* `PRD-02.md` (Phase 1) depicts assessment creation immediately generating a single invite link (`[Save & Create Invite Link]`), whereas the actual build separates assessment setup from per-candidate session creation via `+ Invite Candidate` and adds an optional `candidate_name` column (migration `20260505000002_add_candidate_name_to_sessions.rb`, falling back to `Candidate 1` in UI). *Working assumption:* keep the one-assessment-to-many-candidates flow and optional `candidate_name` behavior, as reusing one assessment configuration across multiple applicants is better product design. (`Status: Remaining`)