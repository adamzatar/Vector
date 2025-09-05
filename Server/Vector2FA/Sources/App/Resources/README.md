# 📂 Vector2FA Resources

This folder contains all **non-code resources** used by the Vector2FA server:
templates, configuration, policies, and reference files.
It’s structured for **clarity, scalability, and team collaboration**.

---

## 📧 Email

### Layouts & Partials
- `Layouts/base.html` → Base HTML scaffold (head, styles, wrapper).
- `Partials/footer.html` / `Partials/footer.txt` → Footer snippets for consistency.

### Templates
- `Templates/otp.txt` → Plaintext OTP code email.
- `Templates/otp.html` → Rich HTML OTP email (branding, styling).
- `Templates/magic-link.html` → Magic login link email.
- `Templates/device-added.html` → New device enrollment notification.
- `Templates/device-removed.html` → Device removed notification.
- `Templates/recovery-codes.html` → Recovery codes delivery email.
- `Templates/suspicious-login.html` → Alert for suspicious login attempt.

### Previews
- `EmailsPreview/otp.preview.json` → Dev/test preview data for OTP emails.
- `EmailsPreview/magic-link.preview.json` → Preview for magic link emails.

---

## 📱 Push

### Templates
- `Templates/challenge.apns.json` → Standard auth challenge push.
- `Templates/challenge.silent.apns.json` → Silent push challenge (background trigger).
- `Templates/device-added.apns.json` → Push notifying of new device.
- `Templates/suspicious-login.apns.json` → Push warning of suspicious login.

---

## 🌍 Internationalization (i18n)
Translation dictionaries for server-driven UI copy:
- `i18n/en.json` → English
- `i18n/fr.json` → French
- `i18n/es.json` → Spanish
- `i18n/ge.json` → German
- `i18n/ar.json` → Arabic

---

## 📜 API

- `openapi.yaml` → OpenAPI 3.1 spec for public API.
- `examples/` → Sample requests/responses for developers:
  - `begin-auth.request.json`
  - `begin-auth.response.json`
  - `verify-challenge.request.json`
  - `verify-challenge.response.json`

---

## ⚙️ Config

- `rate-limits.yaml` → Per-route request throttling rules.
- `security-headers.yaml` → CSP / HSTS / CORS defaults.
- `feature-flags.yaml` → Toggles for experimental / staged features.

---

## 🖥️ Pages

- `errors/404.html` → Branded “Not Found” page.
- `errors/500.html` → Branded “Internal Error” page.

---

## 🌱 Seeds

- `dev-seed.sql` → SQL inserts for development bootstrap.
- `demo-users.csv` → Sample CSV for bulk-importing demo/test accounts.

---

## 🛡️ Policies

- `data-retention.md` → Data lifecycle & purge rules.
- `incident-response.md` → Escalation + comms plan for breaches/outages.

---

## 🧭 Guidelines

- **Consistency**: Match names (`device-added` email ↔︎ `device-added` push).
- **Extensibility**: Add new templates/features by following the same folder conventions.
- **Localization**: Always update `i18n/*.json` when introducing user-facing text.
- **Previews**: Keep `EmailsPreview/` examples up to date for QA/design review.

---
