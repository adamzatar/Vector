# Squashed Bugs Log — Vector2FA
_Last updated: 2025-08-27_

This log tracks fixes that have been verified so they don’t distract future debug runs. Append new entries at the top.

---

## 2025-08-27

### Repo Accessors / DI
- **[FIXED] Duplicate repository accessors caused `ambiguous use of 'challenges' / 'devices'`.**
  - Centralized accessors & wiring in `Repositories.swift`. Removed/avoided duplicates (e.g. from `ChallengeRepository.swift`, others).

- **[FIXED] Legacy Vapor 3 DI types (`ServiceType`, `Container`).**
  - Removed old DI code in repos. Using `Application.storage` only.

### Visibility / API Surface
- **[FIXED] Public methods returning internal models (`Device`, `Challenge`).**
  - Repositories & implementations now use consistent internal visibility; no `public` APIs exposing internal types.

### Repositories
- **[FIXED] `SessionRepository.find(byToken:)` Fluent filters.**
  - Correct key-path filters; added `now` default parameter; compiles & queries as intended.

- **[FIXED] `IdempotencyService` optional-field filter errors.**
  - Query rewritten to use existing fields: `user.id`, `idempotencyKey`, `expiresAt`, `used == false`; added dual header support and `now` param.

- **[FIXED] Device repository wiring duplication.**
  - Kept only `Repositories.swift` `useFluentDeviceRepository()`; removed competing declarations.

### Migrations
- **[FIXED] `.index(...)` API used where not supported.**
  - Removed non-essential plain indexes from:
    - `CreateAccount`, `CreateChallenge`, `CreateDevice`, `CreateEmailCode`
  - Kept critical `UNIQUE` constraints (e.g., email uniqueness; `(userID, idempotencyKey)`).

- **[FIXED] `AddChallengeIdempotency` duplicate/ordering issues.**
  - Made migration a no-op because column + unique are defined in `CreateChallenge`.

### AWS SES (Soto)
- **[FIXED] Wrong SESv2 model names & parameter order.**
  - Correct usage: `Destination`, `Body`, `Message`, `SendEmailRequest(content:..., destination:..., fromEmailAddress: ...)`.

### Misc
- **[NOTE] Warnings about `var res` never mutated.**
  - Non-breaking; optional cleanup left for later.

---
