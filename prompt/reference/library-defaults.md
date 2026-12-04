# Risky library and platform defaults

When code sets nothing, the library's default applies. An agent reading "nothing set" may assume that's safe. Check each library the app uses against this table, at the version in the lockfile. Defaults change between versions; cite the version's docs or source.

| Library or platform | Default to check | Why it matters |
|---|---|---|
| libpq (psql, psycopg, SQLAlchemy with psycopg, most Postgres tools) | `sslmode=prefer` | Uses TLS when the server offers it, but doesn't verify the certificate and falls back to plain text. `require` doesn't verify either, unless a root CA file is present. Only `verify-full` checks the certificate and the hostname. |
| Postgres providers with a private CA | the provider's own root CA | The system trust store doesn't include it, so a verifying client fails and teams switch verification off. Bundle the provider's CA instead. |
| node-postgres (`pg`) | `ssl: { rejectUnauthorized: false }` in app code or examples | Turns verification off. Also check how the version in the lockfile reads `sslmode` in a connection string. |
| Postgrex (Elixir) | `ssl: true` with no `ssl_opts`, or `verify: :verify_none` | Whether `ssl: true` verifies depends on the Postgrex and OTP versions. Read the version's docs and the app's Repo config. |
| Erlang/OTP `:ssl` client | `verify_peer` from OTP 26; `verify_none` before | On OTP 25 or older, outbound TLS doesn't verify unless the code asks. |
| Python `ssl`, requests, httpx, aiohttp | verify on by default | Search for `verify=False`, `CERT_NONE` and `check_hostname = False`. |
| itsdangerous (Flask sessions, Starlette `SessionMiddleware`) | HMAC-SHA1 | CRITICAL by policy, but forging it isn't practical ([rubric.md](../rubric.md) rule 6). The session is signed, not encrypted: anyone holding the cookie can read it. |
| Starlette `SessionMiddleware` | `https_only=False` | The session cookie isn't marked Secure. |
| uvicorn, gunicorn behind a proxy | proxy headers trusted only from localhost (`--forwarded-allow-ips`) | Behind a CDN or load balancer the app sees the wrong scheme and client IP, which affects HTTPS redirects, Secure cookies and per-IP rate limits. Setting it to `*` without a proxy in front trusts anyone's headers. |
| Django | `SESSION_COOKIE_SECURE`, `CSRF_COOKIE_SECURE` False; `SECURE_HSTS_SECONDS` 0 | Cookies are sent over HTTP, and the app sends no HSTS unless something else does. |
| express-session, cookie-session | `cookie.secure` false | The cookie is sent over HTTP. |
| Plug.Session cookie store (Phoenix) | signed, not encrypted, unless `encryption_salt` is set | Anyone holding the cookie can read what's in it. |
| reqwest (Rust) 0.12 | `native-tls` backend | On macOS it uses the system TLS stack, which may not offer TLS 1.3 or hybrid groups to this client. 0.13 defaults to rustls, which offers X25519MLKEM768. |
| Go `crypto/tls` | X25519MLKEM768 on by default from Go 1.24 | Go 1.23 offers a pre-standard Kyber draft group; older builds are classical. Check the Go version of each CLI and binary, not only the app. |
| OpenSSL | X25519MLKEM768 in the default groups from 3.5 | Anything linked to 3.0 to 3.4 is classical. Check the version inside the image, not on the laptop. |
| Node.js | the bundled OpenSSL | `node -p process.versions.openssl` in the production image decides. |
| Error reporters (Rollbar, Sentry, Bugsnag) | request bodies, headers, local variables | Check what each sends by default and what the app turns on. Personal data and tokens end up in a third-party store. |
| CDN SSL mode "Full" (not strict), or "Flexible" | origin certificate not verified, or plain HTTP to the origin | Someone between the CDN and the origin can read and change traffic. |
| Webhook verification helpers | skipped when the secret is unset | A missing env var turns the check off; see [slice-code-and-secrets.md](../slice-code-and-secrets.md), item 7. |
