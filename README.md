# AI API Testing Assistant · v2

Turn an endpoint description into a **structured, scored and runnable** API test suite.

You declare an endpoint and its fields. The assistant produces:

- **Structured test cases** — positive, negative, boundary, security and contract, stored as
  objects (request, expected status, assertions), not prose.
- **Coverage & risk scores** computed from the suite itself.
- **Typed test data** — valid, invalid, empty, boundary and hostile input per field.
- **Runnable artefacts** — Playwright, pytest + httpx and Postman collection, rendered
  deterministically from the same cases.
- **Run history + exports** — JSON, Markdown and CSV for every run.

An LLM (local Ollama or any OpenAI-compatible endpoint) can add extra scenarios on top, but a
deterministic rule engine is always the baseline, so the product works offline, at 3 a.m., in CI,
with no API key.

---

## Quick start

### Windows (PowerShell)

```powershell
cd AI_API_Testing_Assistant_v2
.\run.ps1
```

### macOS / Linux

```bash
cd AI_API_Testing_Assistant_v2
chmod +x run.sh
./run.sh
```

### Manual (any OS)

```bash
python -m venv .venv
# Windows: .venv\Scripts\activate
# macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
python -m uvicorn backend.main:app --reload
```

Then open **<http://127.0.0.1:8000>** — one process serves the UI, the API and the docs.

Nothing else to install: the database defaults to SQLite (`data/app.db`, created on first run),
and the rule engine needs no model. The UI works even if `LLM_PROVIDER=none`.

### Optional: use a local model

```bash
ollama pull llama3
# Ollama running on localhost:11434 is auto-detected
```

If Ollama is offline, generation silently falls back to the rule engine and the run records why.

### Optional: seeds

```bash
python -m scripts.seed_demo      # 4 realistic APIs, one completed run each
```

### Optional: keep MySQL (the original project's database)

```bash
mysql -u root -p < scripts/init_db.sql
pip install -r requirements-mysql.txt
# .env
DATABASE_URL=mysql://root:yourpassword@localhost:3306/ai_testing_assistant
```

---

## What changed from v1 (and why it matters)

v1 was a working prototype but several bugs made it unreliable. v2 keeps the product idea and
fixes the foundation.

| # | v1 problem | Impact | v2 fix |
|---|---|---|---|
| 1 | `@app.post("/generate-testdata")` defined twice; `TestDataRequest` declared twice | One handler silently shadowed the other; test-data generation behaved unpredictably | One route per action, one schema per request, all in `backend/api/` |
| 2 | `request_body` and `test_data_source` were sent by the UI but missing from `APIRequest` | Pydantic dropped them; the real request body was never stored or used | `ApiCreate` accepts `request_body`, derives fields from it, and stores it |
| 3 | `ollama` was imported but missing from `requirements.txt` | Fresh install crashed on import | LLM is called over plain HTTP (`httpx`); no optional SDK to install |
| 4 | MySQL connection opened at import with a hard-coded password (`root` / `123456`) and one shared cursor | Crashes on any other machine; socket timeouts; cross-request cursor races | SQLite default, env-driven `DATABASE_URL`, pooled per-request connections |
| 5 | `coverage_analyzer` searched for the word "xss" inside an LLM string | Coverage % was fiction; a model that said "positive" scored 15% | `services/coverage.py` scores real cases, categories, checks and field coverage |
| 6 | `risk_analyzer` counted missing keywords | Risk level unrelated to the suite | `services/risk.py` combines coverage gaps, missing high-impact checks and priority mix, with drivers |
| 7 | `style.css` was never linked; `<label>` duplicated; stray `</select>` | Styling dead, broken markup, accessibility failures | Clean semantic HTML, one CSS file, keyboard-accessible controls, no CDN |
| 8 | Frontend stored results in `localStorage` and **polled with `setInterval`**; opened a popup | Popup blockers, stale state, no history, refresh lost everything | FastAPI serves the SPA; state lives in the database; hash routing and real fetch calls |
| 9 | `missing_testcases` was computed but never returned | UI could not show the gaps | Coverage response includes `missing`, `checks` and `uncovered_fields` |
| 10 | `allow_origins=["*"]` **with** `allow_credentials=True` | Invalid CORS combination, security smell | Explicit origin allow-list from `CORS_ORIGINS`, credentials off |
| 11 | Generated Playwright scripts came straight from the model | Frequently used `page.goto`, missed assertions, sometimes invalid JS | Scripts are rendered from structured cases: valid syntax, API-only, env-configurable |
| 12 | No tests, no README, no schema file, no way to run generated artefacts | Nothing to verify or hand over | 30 stdlib tests, this README, `scripts/init_db.sql`, run instructions in every generated file header |

### The key design change: structured cases

In v1 a test case was a string such as `"Verify valid email"`. That string cannot be executed,
scored or exported. In v2 a case is:

```json
{
  "category": "negative",
  "title": "email rejects an invalid value ('not-an-email')",
  "priority": "High",
  "source": "rule",
  "payload": {
    "method": "POST",
    "path": "/registration",
    "headers": { "Content-Type": "application/json", "Authorization": "Bearer {{token}}" },
    "body": { "email": "not-an-email", "password": "Str0ng!Passw0rd" }
  },
  "expected": { "status": [400, 422], "assertions": ["validation error is returned"] },
  "tags": ["field:email", "suite:validation"],
  "steps": ["Send POST /registration with invalid email", "Expect 400/422"]
}
```

Everything downstream — coverage, risk, scripts, exports, the UI — is derived from that object.
One source of truth, three output formats.

---

## How it works

```
endpoint + fields + optional body
        │
        ├── services/fields.py      field intent → typed values (email, phone, price, otp…)
        ├── services/testcases.py   baseline suite: positive/negative/boundary/security/contract
        ├── services/llm.py         optional extra cases (ollama | openai | none), strict JSON
        │        └── automatic fallback on timeout/offline/invalid JSON
        ├── services/coverage.py    score from categories, checks, fields covered
        ├── services/risk.py        score from gaps, high-impact checks, priority mix
        ├── services/testdata.py    valid / invalid / empty / boundary / special variants
        └── services/scripts.py     Playwright · pytest+httpx · Postman renderers
                │
                └── repositories.py → SQLite or MySQL (runs, cases, artefacts)
```

### Field intelligence

v1 understood eight hard-coded names; anything else became `valid_<field>`. v2 resolves intent
from the name, so `phoneNumber`, `phone`, `mobile`, `msisdn` and `contact_number` all map to an
E.164 phone rule with valid/invalid/boundary/special values. Unknown fields get a generic rule
that still produces injection probes.

### Scoring that means something

```
Coverage  = weighted categories vs. a target derived from the field count
            (positive 15 · negative 25 · boundary 20 · security 25 · contract 15)
Risk      = missing high-impact checks (auth, injection, IDOR, XSS, mass assignment,
            rate limit, error handling) + thin categories + no Critical cases
```

A 6-field registration endpoint yields 41 cases, 100% coverage and LOW risk. Delete the security
cases and the same endpoint drops to MEDIUM/HIGH with explicit drivers.

### Graceful LLM degradation

```
mode=ai → call provider (60 s timeout, one retry only on transport/5xx)
        ├── valid JSON → merge AI cases with the rule baseline (de-duplicated)
        └── anything else → use the baseline, record the reason in run.summary.llm.error
```

The user never gets an empty result, and the run detail shows which engine actually answered.

---

## Project layout

```
AI_API_Testing_Assistant_v2/
├── backend/
│   ├── main.py              FastAPI app, lifespan, CORS, error handlers, static SPA
│   ├── config.py            env-driven settings (.env supported)
│   ├── schema.py            SQLite + MySQL DDL
│   ├── db.py                connections, pooling, transactions, health check
│   ├── repositories.py      every SQL statement in one place
│   ├── models.py            Pydantic request/response contracts
│   ├── api/
│   │   ├── system.py        /health /meta /projects
│   │   ├── apis.py          API CRUD + testcases/testdata/script generation
│   │   └── runs.py          history, detail, delete, exports
│   └── services/
│       ├── fields.py        field intent rules and payload builders
│       ├── testcases.py     deterministic suite generator
│       ├── coverage.py      structural coverage scoring
│       ├── risk.py          explainable risk scoring
│       ├── testdata.py      typed data variants
│       ├── scripts.py       Playwright / pytest / Postman renderers
│       ├── llm.py           provider abstraction with fallback
│       └── reporting.py     run serialisation, Markdown/CSV/JSON reports
├── frontend/
│   ├── index.html           single page shell
│   └── assets/
│       ├── css/styles.css   design system (no CDN, works offline)
│       └── js/{app,api,ui}.js  hash router, fetch client, view helpers
├── scripts/
│   ├── init_db.sql          optional MySQL schema
│   └── seed_demo.py         demo APIs + runs
├── tests/                   30 stdlib unittest tests
├── requirements.txt         runtime (SQLite + rule engine)
├── requirements-mysql.txt   optional MySQL driver
├── requirements-dev.txt     pytest + ruff
├── .env.example
├── run.ps1 / run.sh
└── README.md
```

### Frontend

Three ES modules, no framework, no build step, no CDN:

- `api.js` — typed fetch client; turns validation errors into readable messages.
- `ui.js` — escaping, toasts, score ring, badges, download/copy helpers, busy state with a
  live elapsed-time counter (so a slow model never looks like a frozen page).
- `app.js` — hash routing (`#/new`, `#/library`, `#/runs`, `#/run/:id`) and five views.

All API output is escaped before it reaches the DOM.

---

## API

Base path `/api`. Interactive docs at `/docs`.

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | DB + LLM status |
| GET | `/meta` | version, provider, dialect, default project |
| GET | `/projects` | projects (default project auto-created) |
| GET | `/apis` | list API definitions |
| POST | `/apis` | create or update (`project_id, endpoint, method`) — idempotent |
| GET | `/apis/{id}` | one API |
| DELETE | `/apis/{id}` | delete API and its runs |
| GET | `/apis/{id}/fields` | resolved field matrix + base payload |
| GET | `/apis/{id}/runs` | runs for this API |
| POST | `/apis/{id}/testcases` | generate the suite + coverage + risk |
| POST | `/apis/{id}/testdata` | generate typed data variants |
| POST | `/apis/{id}/script` | render Playwright / pytest / Postman |
| GET | `/runs` | run history (`limit`, `api_id`, `kind`) |
| GET | `/runs/{id}` | run detail with cases, scores and artefacts |
| DELETE | `/runs/{id}` | delete a run |
| GET | `/runs/{id}/export` | `format=json\|markdown\|csv\|txt` download |

Generation bodies:

```json
{ "mode": "ai", "provider": "ollama", "model": "llama3", "include_security": true }
{ "mode": "rule", "framework": "playwright" }
```

`mode: "rule"` is instant (milliseconds). `mode: "ai"` adds model-designed scenarios and may take
20–60 s with a local model; it falls back automatically.

---

## Configuration

Copy `.env.example` to `.env`. Everything has a working default.

| Variable | Default | Notes |
|---|---|---|
| `APP_HOST` / `APP_PORT` | `127.0.0.1` / `8000` | bind address |
| `DATABASE_URL` | `sqlite:///data/app.db` | or `mysql://user:pass@host:3306/db` |
| `DEFAULT_PROJECT` | `Default Project` | auto-created on startup |
| `CORS_ORIGINS` | localhost dev ports | comma-separated allow-list |
| `LLM_PROVIDER` | `ollama` | `ollama`, `openai`, `none` |
| `LLM_MODEL` | `llama3` | any model the provider serves |
| `LLM_TIMEOUT` | `60` | seconds per attempt |
| `LLM_RETRIES` | `1` | transport/5xx retries only |
| `OLLAMA_BASE_URL` | `http://localhost:11434` | |
| `OPENAI_BASE_URL` | `https://api.openai.com/v1` | any compatible endpoint |
| `OPENAI_API_KEY` | empty | required for `openai` |
| `LOG_LEVEL` | `INFO` | |
| `ENABLE_DOCS` | `true` | set `false` to hide `/docs` |

Secrets are never sent to the browser: `/api/meta` exposes only the provider name and model.

---

## Using the generated artefacts

Every generated file starts with a header explaining how to run it.

### Playwright

```bash
npm init -y
npm i -D @playwright/test
npx playwright test suite.spec.js
```

```bash
API_BASE_URL=https://api.staging.example.com API_TOKEN=eyJ... npx playwright test
```

The suite uses `request.get/post/patch/...` only — no `page.goto`, no UI automation — and asserts
status codes with `expect([...]).toContain(...)`.

### pytest + httpx

```bash
pip install pytest httpx
API_BASE_URL=http://127.0.0.1:8000 API_TOKEN=... pytest -q test_api.py
```

Each case becomes one test function with an explicit `timeout=20.0` and assertion message.

### Postman

Import `collection.json`. It ships with `api_base_url` and `token` variables and `pm.test`
scripts asserting the expected status codes.

### Reports

`GET /api/runs/{id}/export?format=markdown` produces a ticket-ready report: endpoint, engine,
coverage table, risk drivers, recommendations, all cases and the script. `csv` is for
spreadsheets, `json` for further automation.

---

## Tests

```bash
python -m unittest discover -s tests -t . -v     # 30 tests, stdlib only
# or
pip install -r requirements-dev.txt
pytest -q
```

Coverage of the test suite:

- field intent resolution and payload merging
- every generated case has a valid shape, path templates resolved, security toggle
- full suite scores 100/LOW; thin suite is flagged; empty suite is HIGH
- Playwright output is API-only; pytest output compiles; Postman output parses
- HTTP: health, meta/docs, idempotent create, endpoint normalisation, method validation,
  404s, generation with AI fallback, exports (incl. rejected format), cascade delete

Tests run against a throwaway SQLite file and `LLM_PROVIDER=none`, so they never touch your data
or the network.

---

## Roadmap

The current version generates and scores suites; it does not execute them. Natural next steps:

1. **Real execution** — run a generated suite against a live base URL, store pass/fail and
   response timings per case, and turn coverage into *verified* coverage.
2. **OpenAPI/Swagger import** — derive endpoints, fields and schemas from a spec instead of
   typing them.
3. **CI integration** — a `POST /api/runs/{id}/execute` endpoint plus a GitHub Action; fail the
   build on new risk drivers.
4. **Auth and teams** — users, projects, per-project API tokens, audit log.
5. **Scheduling and drift detection** — re-run on a cron and diff the suite between versions.
6. **More targets** — k6/Locust load profiles, Schemathesis property tests, Newman CLI runner.

---

## License / provenance

Rebuilt from the original `AI_API_Testing_Assistant` project. The original folder is untouched;
this is a separate, self-contained v2.
