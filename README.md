# MealMate

> **Eat well, wherever you are.** A high-protein meal planner with a Rwandan / East African lens, paired with real nutrition-label checks from Open Food Facts.

MealMate is a **Node.js + Express** web app with a vanilla HTML/CSS/JavaScript dark dashboard. It solves a genuine everyday problem: choosing affordable, protein-rich meals and understanding the packaged food labels in your hand — without guessing or paying for an API key.

**Repository:** <https://github.com/kelvinbruce110/mealMateApp>

**Status:** Complete. The app runs locally and is **live** on the ALU intranet at **<https://mealmate.kelvinbruce.dynv6.net/>** (with <https://13.40.43.83/> and plain HTTP as fallbacks), load-balanced across two web servers. See [Live deployment](#live-deployment).

---

## Assignment coverage

| Requirement | Status | Where |
| --- | --- | --- |
| Web application with HTML/CSS/JS frontend | Done | `public/` |
| At least one external API | Done — two key-free APIs | TheMealDB, Open Food Facts |
| Search, filtering and sorting | Done | Recipe finder and Label check panels |
| Clear, interactive presentation | Done | Cards, macros, protein meters, compare view |
| Graceful error handling | Done | Timeouts, retries, alerts, per-source health badges |
| API keys handled securely | Not applicable — no keys required | `.env` is git-ignored |
| Deployed to Web01 and Web02 | Done | `18.132.198.239`, `13.135.162.185` |
| Load balancer distributing traffic | Done | HAProxy on `13.40.43.83` |
| HTTPS with a valid certificate | Done | `https://mealmate.kelvinbruce.dynv6.net/` |
| README: local run and deployment | Done | This file |
| GitHub repository with `.gitignore` | Done | Link above |
| Demo video (≤ 2 minutes) | Done | <https://youtu.be/GgTJCQxFLKw> |

---

## Why this project is personal

The app was designed around two real needs: daily meal decisions in **Rwanda** and a **high-protein / muscle-building** health goal.

A deliberate design note: TheMealDB lists a `Rwandan` region but currently returns **zero** Rwandan recipes. Rather than pretending otherwise, the default "Rwanda & East Africa staples" preset honestly combines:

- the available **Kenyan** regional recipes, and
- recipes built from staples commonly used in Rwandan kitchens: **chicken, plantain, cassava and peanuts**.

Every result is labelled with its real source region, and the README explains this limitation.

---

## Features (graded functionality)

| Requirement | How MealMate meets it |
| --- | --- |
| Practical purpose | Helps users find protein-rich meals from ingredients they actually use, and compare real packaged-food nutrition per 100 g. |
| External API usage | **Two** public REST APIs, both key-free: TheMealDB (recipes) and Open Food Facts (labels). |
| Search | Search recipes by name; search food products by text; look up an exact barcode. |
| Filtering | Region, category, main ingredient, high-protein-only; product filters for minimum protein, maximum sugar, Nutri-Score and NOVA group. |
| Sorting | Meals by protein cue / name; products by protein, sugar, calories or name. |
| Clear presentation | Dark dashboard with card grids, protein meters, macro tiles and Nutri-Score badges; full recipe modal with tickable ingredient checklist and method. |
| Comparison / favourites | Save meals and products to `localStorage` (no login needed), then compare up to three side by side. |
| Error handling | Timeouts, bounded retries with backoff, typed errors with HTTP codes, friendly in-app alert + Retry, empty states, per-source health badges, and graceful degradation if one API is down. |
| Security (bonus) | Strict server-side input validation, allow-listed filter values, output rendered with `textContent` (no HTML injection), restrictive CSP and security headers. |
| Tests (bonus) | **33 automated tests** using Node's built-in test runner, covering validation, parsing, caching/retries, filtering/sorting and HTTP routes. |
| Caching (bonus) | In-process TTL cache reduces upstream calls and respects Open Food Facts rate limits. |

---

## APIs used and credits

### 1. TheMealDB — recipe data

- Official docs: <https://www.themealdb.com/api.php>
- API guide: <https://www.themealdb.com/docs_api_guide.php>
- Endpoints used (free V1):
  - `GET /api/json/v1/1/search.php?s=<name>`
  - `GET /api/json/v1/1/filter.php?a=<area>` / `?c=<category>` / `?i=<ingredient>`
  - `GET /api/json/v1/1/lookup.php?i=<id>`
  - `GET /api/json/v1/1/list.php?a=list` / `?c=list` / `?i=list`
- Credit: **TheMealDB** and its community contributors, proudly built in the UK. The API and site remain free at point of access; MealMate uses the free tier only.

### 2. Open Food Facts — nutrition labels

- Main site: <https://world.openfoodfacts.org/>
- API documentation: <https://openfoodfacts.github.io/openfoodfacts-server/api/>
- Full-text search (Search-a-licious): <https://search.openfoodfacts.org/>
- Endpoints used:
  - `GET https://search.openfoodfacts.org/search?q=<term>&page_size=24&fields=...`
  - `GET https://world.openfoodfacts.org/api/v2/product/<barcode>.json?fields=...`
- Credit: **Open Food Facts** contributors and the non-profit Open Food Facts team. Data is published under the [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1.0/); product images under CC BY-SA 3.0. MealMate sends a descriptive `User-Agent` in the form `MealMate/1.0 (contact@example.com)` as requested by the API docs.

> **Implementation note:** Open Food Facts' legacy full-text endpoint (`/cgi/search.pl`) was returning HTTP 503 globally during development, and `/api/v2/search` only supports structured filters. The official successor, Search-a-licious, works and is used for text search; barcode lookups use the product API.

### No API keys required

Both sources are public and key-free, so **there are no API keys or secrets to hide or submit**. There is no login system either, so there are no credentials to provide. The included `.env.example` only contains optional non-secret settings (contact email, host/port, cache TTL, server name). `.env` is git-ignored so local configuration never enters the repository.

---

## Local setup

Tested locally with **Node.js 26.13.1** and **npm 11.20.0**; the live servers run **Node.js 22**. The code targets Node 20+.

```bash
# 1. From the repository root (this folder)
npm install

# 2. Optional: customise local settings
copy .env.example .env        # Windows
cp .env.example .env          # macOS / Linux

# 3. Run the app
npm start
```

Open <http://127.0.0.1:5000/>. For automatic restarts while editing:

```bash
npm run dev
```

### Run the tests

```bash
npm test
```

Expected result: **33 passing tests**. Tests use stubbed API clients, so they never need network access.

### Environment variables (all optional)

| Variable | Default | Purpose |
| --- | --- | --- |
| `MEALMATE_HOST` | `127.0.0.1` | Bind address. Use `0.0.0.0` when running behind a reverse proxy. |
| `MEALMATE_PORT` | `5000` | Local port. |
| `MEALMATE_CONTACT_EMAIL` | `mealmatestudent@example.com` | Contact in the Open Food Facts User-Agent — **replace with your own email**. |
| `MEALMATE_CACHE_TTL` | `600` | Upstream response cache lifetime in seconds (`0` disables). |
| `MEALMATE_SERVER_NAME` | `local` | Reported by `/api/health`; set to the hostname on each web server to prove load balancing. |
| `MEALMATE_REQUEST_TIMEOUT_MS` | `8000` | Per-request timeout in milliseconds. |
| `MEALMATE_MAX_RETRIES` | `2` | Retries for timeouts / 429 / 5xx. |
| `MEALMATE_RETRY_BASE_MS` | `250` | Base delay for exponential backoff. |
| `MEALMATE_CORS_ORIGINS` | *(empty)* | Comma-separated allow-list of browser origins. |

---

## Live deployment

**Live URL: <https://mealmate.kelvinbruce.dynv6.net/>** — `https://13.40.43.83/` and plain HTTP at `http://13.40.43.83/` still work as fallbacks.

MealMate is deployed on the ALU intranet across three Ubuntu 20.04 servers:

| Role | Host | Address | Software |
| --- | --- | --- | --- |
| Load balancer | `7356-lb-01` | `13.40.43.83` | HAProxy 2.0, TLS termination + HTTP round-robin |
| Web server | `7356-web-01` | `18.132.198.239` | nginx → Node.js 22 / Express on `127.0.0.1:5000` |
| Web server | `7356-web-02` | `13.135.162.185` | nginx → Node.js 22 / Express on `127.0.0.1:5000` |

**Request flow:** browser → HAProxy `:443` (TLS) → nginx on a web node → Express. Plain HTTP on `:80` uses the same backend.

- The app lives in `/opt/mealmate` and runs under a `mealmate.service` systemd unit that is enabled at boot with `Restart=always`.
- Dependencies are installed with `npm ci --omit=dev`; `node_modules` is never copied between machines.
- nginx serves `/static/*` directly from `/opt/mealmate/public/static/`, proxies `/` and `/api/` to `127.0.0.1:5000`, and forwards `Host`, `X-Real-IP`, `X-Forwarded-For` and `X-Forwarded-Proto`.
- HAProxy uses `balance roundrobin` with health checks. `/api/health` reports `served_by`, so refreshing alternates between `7356-web-01` and `7356-web-02` — proof that the load balancer is working.
- Settings come from each node's own `/opt/mealmate/.env` (git-ignored). The servers use `MEALMATE_REQUEST_TIMEOUT_MS=15000` because Open Food Facts can occasionally take longer than the 8 s local default.
- No secrets, credentials or `.env` files are committed.

### Load balancer configuration

`/etc/haproxy/haproxy.cfg` on `7356-lb-01`:

```haproxy
global
    maxconn 256

defaults
    mode http
    timeout connect 5s
    timeout client 50s
    timeout server 50s

frontend http_front
    bind *:80
    acl is_domain hdr(host) -i www.kelvinbruce.dynv6.net
    acl is_mealmate hdr(host) -i mealmate.kelvinbruce.dynv6.net
    acl is_acme path_beg /.well-known/acme-challenge/
    http-request redirect scheme https code 301 if !{ ssl_fc } is_domain !is_acme
    http-request redirect scheme https code 301 if !{ ssl_fc } is_mealmate !is_acme
    use_backend acme_backend if is_acme
    default_backend http_back

frontend https_front
    bind *:443 ssl crt /etc/ssl/ip-13.40.43.83.pem crt /etc/ssl/kelvinbruce.dynv6.net.pem crt /etc/ssl/mealmate.kelvinbruce.dynv6.net.pem
    default_backend http_back

backend http_back
    balance roundrobin
    server 7356-web-01 18.132.198.239:80 check
    server 7356-web-02 13.135.162.185:80 check

backend acme_backend
    server acme 127.0.0.1:8081
```

`check` enables active health checks and `balance roundrobin` alternates requests between the two nodes. Because `/api/health` reports `served_by`, repeated requests visibly alternate between `7356-web-01` and `7356-web-02`.

The IP certificate is listed first so it is the default certificate for clients that connect to the IP without SNI. The `www.kelvinbruce.dynv6.net` and `mealmate.kelvinbruce.dynv6.net` certificates are selected by SNI, so the intranet site and MealMate can share the same TLS listener. `acme_backend` exists only so Certbot can answer HTTP-01 challenges on port 80 without stopping HAProxy.

### HTTPS / TLS

The preferred address is a proper DNS name, so it gets a normal 90-day certificate:

- **<https://mealmate.kelvinbruce.dynv6.net/>** uses a standard Let's Encrypt certificate (`DNS:mealmate.kelvinbruce.dynv6.net`) valid for 90 days. The `A` record for `mealmate.kelvinbruce.dynv6.net` points at the load balancer, `13.40.43.83`.
- It is managed by **Certbot 5.10** (snap) in `/etc/letsencrypt-mealmate`, separate from both the IP certificate and the intranet certificate.
- A systemd timer, `mealmate-web-cert-renew.timer`, runs `certbot renew` daily (with a randomized delay). Renewal uses the same HTTP-01 route through HAProxy, so HAProxy is never stopped.
- The deploy hook `/usr/local/sbin/deploy-mealmate-web-cert.sh` rebuilds `/etc/ssl/mealmate.kelvinbruce.dynv6.net.pem`, validates the HAProxy configuration, and only then reloads HAProxy — a bad certificate cannot break the listener.

The IP address remains available as a fallback:

- **`https://13.40.43.83/`** uses a Let's Encrypt certificate whose identifier is the IP address itself (`IP Address:13.40.43.83`). Let's Encrypt IP certificates are short-lived by design: **160 hours (about six days)**.
- The IP certificate is managed by **Certbot 5.10** (snap) in a separate configuration directory, `/etc/letsencrypt-ip`, so it cannot interfere with the other certificates.
- Issuance of the IP certificate uses the `shortlived` profile and **HTTP-01** validation. HAProxy forwards `/.well-known/acme-challenge/` to Certbot's temporary standalone listener on `127.0.0.1:8081`, so no service is stopped while this certificate renews.
- **Renewal is automated** by `mealmate-ip-cert-renew.timer` (daily, with a randomized delay). The renewal config uses `renew_before_expiry = 3 days`, so a new certificate is requested roughly every three days — inside Let's Encrypt's duplicate-certificate rate limit.
- The deploy hook `/usr/local/sbin/deploy-mealmate-ip-cert.sh` rebuilds `/etc/ssl/ip-13.40.43.83.pem`, validates the HAProxy configuration, and reloads HAProxy.
- The certificate is bound to the Elastic IP `13.40.43.83`; if that address ever changes, the certificate must be reissued for the new IP.
- The domain certificate for `www.kelvinbruce.dynv6.net` is unchanged and still served by SNI.

Check the live certificates:

```bash
curl -sSI https://mealmate.kelvinbruce.dynv6.net/ | head -1
echo | openssl s_client -connect 13.40.43.83:443 -servername mealmate.kelvinbruce.dynv6.net 2>/dev/null \
  | openssl x509 -noout -subject -dates -ext subjectAltName

curl -sSI https://13.40.43.83/ | head -1
echo | openssl s_client -connect 13.40.43.83:443 -servername 13.40.43.83 2>/dev/null \
  | openssl x509 -noout -subject -dates -ext subjectAltName
```

### nginx configuration on each web node

Simplified excerpt of the site config:

```nginx
server {
    listen 80 default_server;
    server_name _;

    server_tokens off;
    client_max_body_size 16k;

    gzip on;
    gzip_types text/css application/javascript application/json image/svg+xml;

    location /static/ {
        alias /opt/mealmate/public/static/;
        expires 1h;
        add_header X-Content-Type-Options nosniff always;
    }

    location /api/ {
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location / {
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Static assets are served directly by nginx; Node handles only the HTML shell and the JSON API. These nginx settings are applied by `deploy-mealmate.sh`; rerunning it rolls them out one node at a time.

### Zero-downtime redeployment

The deployment helper used during development (`deploy-mealmate.sh`, kept outside this repository because it contains intranet host addresses) performs a rolling deploy:

1. **Preflight.** Both nodes must answer `/api/health`; `FORCE=1` overrides this for a first install.
2. **Stage.** The release is unpacked to `/opt/mealmate.new`, dependencies are installed with `npm ci --omit=dev`, and every server-side source file is syntax-checked with `node --check` while the old version keeps serving.
3. **Swap.** `mealmate.service` is stopped, the old release is moved to `/opt/mealmate.prev`, the new one is moved into place, and the service is started.
4. **Gate.** The script waits for a local health check, then checks the node directly and through the load balancer before touching the second node.
5. **Rollback.** If the health check fails, the previous release is restored automatically.

HAProxy health checks take a restarting node out of rotation within a few seconds, so the other node carries essentially all traffic during the swap. Manual equivalent for one node:

```bash
sudo mkdir -p /opt/mealmate.new
sudo tar -xzf mealmate-release.tar.gz -C /opt/mealmate.new --strip-components=1
cd /opt/mealmate.new && sudo npm ci --omit=dev

sudo systemctl stop mealmate
sudo rm -rf /opt/mealmate.prev
sudo mv /opt/mealmate /opt/mealmate.prev
sudo mv /opt/mealmate.new /opt/mealmate
sudo systemctl start mealmate

# Verify this node, then the load balancer over TLS:
curl http://18.132.198.239/api/health
curl https://mealmate.kelvinbruce.dynv6.net/api/health
curl https://13.40.43.83/api/health
```

Repeat on the second node only after the first is healthy. Health-check only:

```bash
bash deploy-mealmate.sh --check
```

Useful overrides: `FORCE=1` (first install / known-degraded cluster), `SKIP_NGINX=1` (app only), `SKIP_LB_CHECK=1` (skip the inter-node LB gate), `HEALTH_RETRIES=30`, `WEB_SERVERS="ip1 ip2"`, `LB_IP=...` and `APP_HOST=...` (the public HTTPS hostname checked after deployment).

---

## How the app is structured

```text
mealMateApp/
├── package.json               # npm scripts + dependencies
├── package-lock.json          # reproducible installs (commit this)
├── .env.example
├── .gitignore
├── README.md
│
├── src/
│   ├── server.js              # Express entry point
│   ├── app.js                 # app factory, security headers, static serving
│   ├── routes.js              # /api/... endpoints
│   ├── clients.js             # TheMealDB + Open Food Facts clients, retries
│   ├── services.js            # normalisation, filtering, sorting, protein cues
│   ├── validation.js          # strict query-string validation
│   ├── cache.js               # TTL cache
│   ├── config.js              # environment-based settings
│   └── env.js                 # lightweight .env loader
│
├── public/
│   ├── index.html             # dashboard markup
│   └── static/
│       ├── app.js             # frontend logic; renders data via textContent
│       └── styles.css         # dark dashboard theme
│
└── tests/
    ├── validation.test.js
    ├── services.test.js
    ├── clients.test.js
    └── routes.test.js
```

### HTTP API

| Endpoint | Description |
| --- | --- |
| `GET /` | Dashboard UI |
| `GET /api/health` | Liveness + `served_by` hostname (useful for the load balancer test) |
| `GET /api/meta` | Region/category/ingredient filter options + local-preset explanation |
| `GET /api/status` | Live reachability of both upstream APIs |
| `GET /api/meals?q=&area=&category=&ingredient=&sort=&protein_only=` | Recipe discovery |
| `GET /api/meals/<id>` | Full recipe detail |
| `GET /api/products?q=&min_protein=&max_sugar=&max_grade=&max_nova=&sort=` | Label search |
| `GET /api/products/barcode/<code>` | Exact barcode lookup |

Errors return JSON such as:

```json
{"error": {"code": "upstream_error", "message": "Open Food Facts is busy...", "source": "Open Food Facts", "status": 503, "retryable": true}}
```

---

## Honest limitations

1. **Protein cue score is an estimate, not laboratory data.** TheMealDB does not publish nutrition values, so MealMate derives a transparent 0–100 score from protein-rich ingredient/name keywords (chicken, beef, fish, eggs, beans, peanuts, etc.). The UI says *"cue"* everywhere so users are not misled. Real gram values come only from Open Food Facts product labels.
2. **No Rwandan recipes upstream.** The local preset uses Kenyan recipes plus Rwandan staples, as explained above.
3. **Community data quality.** Open Food Facts data is user-contributed and may be incomplete; missing values are shown as `–` rather than invented.
4. **Favourites are per-browser.** They live in `localStorage`; there is no account sync (intentionally, for this phase).
5. **Search is submit-triggered**, not search-as-you-type, to respect upstream rate limits (Open Food Facts allows ~10 search requests/min/IP).
6. **The IP fallback uses a deliberately short-lived certificate.** The preferred URL (`https://mealmate.kelvinbruce.dynv6.net/`) has a normal 90-day certificate, but the bare-IP fallback can only use a Let's Encrypt IP certificate, which lasts six days and is renewed every three. Plain HTTP is left working so a renewal failure cannot take every URL offline.

---

## Performance

- **Application cache.** `src/cache.js` keeps upstream responses for 10 minutes (configurable with `MEALMATE_CACHE_TTL`) in a bounded 300-entry TTL cache. Repeat searches and reference-list loads do not call TheMealDB or Open Food Facts again.
- **Compression.** nginx gzips HTML, CSS, JavaScript, JSON and SVG responses.
- **Static assets served by nginx.** `/static/*` is read directly from `/opt/mealmate/public/static/` with a one-hour cache, so Node does not handle CSS or JavaScript requests.
- **HTTP caching.** Express emits ETags for JSON responses, and nginx adds `Cache-Control` for static files.
- **Bounded upstream calls.** Requests have a 15 s server timeout, two retries with exponential backoff, and a descriptive `User-Agent`, so a slow API cannot tie up the app.

## Security

- **Strict input validation.** Every query-string value is checked against a strict pattern or an allow-list (`src/validation.js`) before it reaches an upstream API or a cache key.
- **XSS protection.** The frontend inserts all dynamic values with `textContent`; URLs are allow-listed by host. A strict CSP (`default-src 'self'`, `script-src 'self'`, no inline scripts) blocks injected code.
- **Security headers.** Express sets `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy` and CSP. nginx adds `server_tokens off`, a 16 KB request-body cap, dotfile denial and `nosniff` for static files.
- **SQL injection is not applicable.** MealMate has no SQL database. User input is never interpolated into a query; upstream requests are built with `URLSearchParams`.
- **Transport encryption.** HTTPS is terminated at HAProxy with Let's Encrypt certificates — a 90-day certificate for the branded hostname and a short-lived IP certificate as a fallback. Both renew automatically, and HAProxy is reloaded only after a new certificate passes validation.
- **Secrets.** No API keys or credentials exist. `.env` is git-ignored and `.env.example` contains only non-secret defaults.

## Bonus features

| Bonus area | Status | Implementation |
| --- | --- | --- |
| Performance / caching | Done | TTL cache in `src/cache.js`; nginx gzip, direct static serving and cache headers |
| Advanced security | Done | Validation, allow-lists, CSP, XSS-safe rendering, body-size limit; nginx hardening; HTTPS with automated certificate renewal |
| User authentication / personalization / visualization | Not included | Would require new source and frontend files |
| Docker / Kubernetes | Not included | Would require container and orchestration files |
| CI/CD pipeline | Not included | Would require workflow files and repository secrets |

The two implemented bonus areas are covered in the sections above.

---

## Demo video

> **Demo video:** [MealMate App Functionality Demo](https://youtu.be/GgTJCQxFLKw) (2 minutes)

The recording covers: searching recipes, filtering by region / category / protein, opening a full recipe, checking a packaged product by barcode, saving favourites and comparing them side by side, and a quick `/api/health` refresh showing the load balancer alternating between the two web servers.

### Repository scope

Application source, tests and documentation are committed. Server-side configuration (the nginx site, the systemd unit and the HAProxy config) and the deployment helper (`deploy-mealmate.sh`) are managed outside the public repository because they contain intranet host addresses. No credentials, `.env` files or API keys are included in the repository.

---

## Challenges encountered and how they were handled

1. **TheMealDB's `Rwandan` filter returns no meals.** Verified against the live API; replaced the naive assumption with a transparent regional + staple preset and an in-app explanation.
2. **Open Food Facts search endpoints returning 503.** Confirmed this is a known global issue with the legacy search; migrated text search to the official Search-a-licious endpoint and kept barcode lookups on the stable product API.
3. **Migrating the Flask prototype to Express.** Rebuilt the backend as ES modules, ported validation/services/routes, replaced pytest with Node's built-in test runner and supertest, and confirmed the same frontend works unchanged against the new API.
4. **Upstream rate limits.** Added a TTL cache, submit-triggered (not keystroke-triggered) search, bounded retries and a descriptive User-Agent.
5. **Untrusted data in the UI.** All dynamic content is inserted with `textContent`; URLs are allow-listed by host; CSP and validation reject script-like input (verified with a `<script>` query returning HTTP 400).
6. **Running behind a single load balancer.** Express binds to `127.0.0.1` on each web node while HAProxy owns the public address. Confirmed correct round-robin distribution with `/api/health` and the `X-Served-By` header instead of assuming it worked.
7. **Slow third-party API.** Open Food Facts occasionally exceeded the 8 s default, so the servers use `MEALMATE_REQUEST_TIMEOUT_MS=15000` while retries stay bounded — a slow upstream degrades into a clear error message instead of a hung request.
8. **Zero-downtime redeployment.** Restarting both nodes at once would take the app offline. The deploy script stages and syntax-checks the new release first, then swaps one node at a time behind HAProxy health checks, keeping `/opt/mealmate.prev` for automatic rollback.
9. **Static asset latency.** Serving CSS and JavaScript through Node added avoidable work to the application process. nginx now serves `/static/*` directly from disk with gzip and a one-hour cache, leaving Node for the API and the HTML shell.
10. **HTTPS with no DNS name at first.** The intranet gave MealMate no hostname, and a normal domain certificate cannot cover an IP address. Let's Encrypt now issues IP-address certificates, but only with a six-day lifetime. Added an IP-SAN certificate via Certbot 5.10, routed HTTP-01 challenges through HAProxy, and automated renewal every three days with a validated HAProxy reload. Later added a dynv6 `A` record so the app also answers at `mealmate.kelvinbruce.dynv6.net`, which gets a standard 90-day certificate. Both certificates are served from the same HAProxy listener by SNI, and HTTP is kept as a fallback.

---

## Credits

- **TheMealDB** — recipe data and images (<https://www.themealdb.com/api.php>).
- **Open Food Facts** and **Search-a-licious** — nutrition data and full-text search (<https://world.openfoodfacts.org/>, <https://search.openfoodfacts.org/>).
- **Express** — Node.js web framework.
- **Node.js built-in test runner** and **Supertest** — automated testing.
- No third-party UI framework or template was used; the dashboard is original HTML/CSS/JS.
