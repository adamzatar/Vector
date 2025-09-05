_This log tracks issues fixed during bring-up. Keep it current so we don’t chase the same ghosts twice._

## 2025-08-27

### 1) Duplicate repository accessors / ambiguous `challenges`
**Symptom:** `invalid redeclaration of 'challenges'` and “ambiguous use of 'challenges'”.  
**Root cause:** Competing accessors scattered across multiple files (`ChallengeRepository.swift`, `Repositories.swift`, etc.).  
**Fix:** Centralized DI in `Repositories.swift` only; removed/avoided duplicate `Application`/`Request` accessors elsewhere.  
**Files:**  
- `Sources/App/Persistence/Repositories/Repositories.swift` (single source of truth)  
- `Sources/App/Persistence/Repositories/ChallengeRepository.swift` (no accessors; protocol only)

---

### 2) Visibility mismatches with models (public methods returning internal types)
**Symptom:** “method cannot be declared public because its result uses an internal type” for `Device`/`Challenge`.  
**Root cause:** Public repo APIs returning package-internal Fluent models.  
**Fix:** Made repository protocols/impls internal (module-default) so signatures referencing internal models compile cleanly.  
**Files:**  
- `DeviceRepository.swift` (internal protocol)  
- `FluentDeviceRepository.swift` (internal struct)  
- `ChallengeRepository.swift` (internal where needed)

---

### 3) Old Vapor 3/4 container types left in code
**Symptom:** “cannot find type 'Container' / 'ServiceType' in scope”.  
**Root cause:** Legacy DI helpers from older Vapor versions.  
**Fix:** Removed old provider structs; use `Application.storage` accessors in `Repositories.swift`.  
**Files:**  
- `FluentDeviceRepository.swift` (cleaned)  
- `Repositories.swift` (modern DI)

---

### 4) Fluent filter misuse & key-path inference failures
**Symptom:** “no exact matches in call to filter”, “cannot infer key path type…” on queries.  
**Root cause:** Mixed value vs field filters and nil comparisons.  
**Fix:** Use field filters consistently; for “unused” challenges, rely on boolean `used == false` (not optional), and timestamp comparisons via key paths.  
**Files:**  
- `IdempotencyService.swift` (`used == false`, proper key paths)  
- `FluentChallengeRepository.swift` (consistent filters)

---

### 5) Migration API mismatches (indexes & deleteUnique)
**Symptom:** “value of type 'SchemaBuilder' has no member 'index'”, “extra argument 'name' in call”.  
**Root cause:** Non-existent helpers in current Fluent; wrong signature for `deleteUnique`.  
**Fix:** Removed non-essential secondary indexes; created uniques only where needed; converted “AddChallengeIdempotency” to a no-op since base migration already defines the column+unique.  
**Files:**  
- `CreateAccount.swift`, `CreateDevice.swift`, `CreateEmailCode.swift`, `CreateChallenge.swift` (no `.index(...)`, keep `.unique(...)`)  
- `AddChallengeIdempotency.swift` (no-op)

---

### 6) Device repository cleanup
**Symptom:** Confusion between duplicates and DI wiring.  
**Root cause:** Reintroduced accessors in repo files.  
**Fix:** Keep only protocol + implementation; DI lives in `Repositories.swift`.  
**Files:**  
- `DeviceRepository.swift` (protocol only)  
- `FluentDeviceRepository.swift` (impl only)

---

### 7) Session repository time filter
**Symptom:** Filter overload errors in `find(byToken:)`.  
**Root cause:** Implicit `Date()` in chained filter caused inference issues in some contexts.  
**Fix:** Signature `find(byToken:now:on:)` with explicit `now`; used consistent field filters.  
**Files:**  
- `SessionRepository.swift`

---

### 8) SES (Soto v6) API usage
**Symptom:** “type 'SESv2' has no member 'EmailDestination'”, argument order errors.  
**Root cause:** Wrong type names/order for Soto v6 SESv2.  
**Fix:** Use `SESv2.Destination`, `SESv2.Message(body:subject:)`, and `SendEmailRequest(content:destination:fromEmailAddress:)`; async/await without `.get()`.  
**Files:**  
- `SESEmailSenderSoto.swift`

---

### 9) Minor logging/response warnings
**Symptom:** “variable 'res' was never mutated” in helpers.  
**Root cause:** `var` where `let` suffices.  
**Fix:** Adjusted code paths to create and return `Response` cleanly.  
**Files:**  
- `Result+Vapor.swift`

---

### 10) Idempotency service header handling & filters
**Symptom:** Filter/type errors & header variability.  
**Root cause:** Only one header name handled; mixed filter styles.  
**Fix:** Support `X-Idempotency-Key` or `Idempotency-Key`; use consistent Fluent field filters.  
**Files:**  
- `IdempotencyService.swift`

---

## Watchlist (not bugs, just tech debt / future hardening)
- Add non-unique indexes later via raw SQL (SQLKit) if query plans need it.  
- Consider DTOs if we ever need to publicize repo protocols across modules.  
- Ensure AWS client shutdown is invoked on app shutdown hook.  
- Add unit tests for repo filters & migrations.
