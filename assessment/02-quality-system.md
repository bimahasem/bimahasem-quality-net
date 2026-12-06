## 1. Overview: Two-Part Quality Net

To prevent the systemic defects identified in `01-audit.md` from reaching production silently, the quality net enforces quality at two distinct checkpoints:

1. **Workflow Gate (`Definition of Ready Gate` — `.github/scripts/check_pr_ready.rb` + `.github/pull_request_template.md`):**  
   Blocks any Pull Request targeting `main` before merge if required upstream inputs are missing or empty:
   - Descriptive PR title (rejects `WIP`, `Draft`, `Test`, `Update`, or titles under 10 characters).
   - `## Linked Spec / PRD` referencing a PRD section, specification, or audit ID (`AUD-*`).
   - `## Acceptance Criteria` containing verifiable `Given / When / Then` conditions.
   - `## Solution & Design Plan` explaining the architectural approach (minimum 20 characters).
   - Automated test coverage requirement: any change under `api/app/`, `api/config/routes.rb`, `api/db/migrate/`, or `web/src/` must include corresponding test changes in `api/spec/` or `web/src/*.test.*`.

2. **Automated Code & Contract Net (`.github/workflows/quality-gate.yml`):**  
   Runs on every push and Pull Request to `main`:
   - **`Backend RSpec Security & Integrity Net`:** Boots an isolated PostgreSQL 15 service, creates the `ai_interview` schema, loads `schema.rb`, and runs targeted regression specs in `api/spec/`.
   - **`Frontend Typecheck & Build Net`:** Installs Node dependencies (`npm ci`) and verifies TypeScript/Vite compilation (`npm run build`) in `web/`.

---

## 2. How to Run the Quality Net

### Running in CI (GitHub Actions)
- Triggered automatically on every `push` to `main` and every `pull_request` targeting `main` via `.github/workflows/quality-gate.yml`.

### Running Locally
1. **Backend Security & Integrity Specs (`api/`):**
   ```bash
   cd api
   RAILS_ENV=test bundle exec rails db:schema:load
   bundle exec rspec --format documentation