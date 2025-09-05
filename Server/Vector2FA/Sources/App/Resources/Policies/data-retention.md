# Data Retention Policy – Vector2FA

_Last updated: 2025-08-30_

## Purpose
This policy defines how long Vector2FA retains authentication data, user information, and related logs.  
It ensures compliance with privacy regulations (e.g., GDPR, CCPA) while maintaining service reliability and security.

---

## 1. User Accounts
- **Active accounts**: retained indefinitely until the user deletes their account.
- **Deleted accounts**: data is anonymized or purged within **30 days** of deletion request.

---

## 2. Authentication Data
- **TOTP secrets, device keys, recovery codes**: stored until explicitly revoked by the user.
- **Challenges (pending/expired)**: retained for **7 days**, then automatically purged.
- **Audit logs of authentication events**: retained for **90 days** for security investigations.

---

## 3. Communication Records
- **Emails and push notifications**: transient, not stored beyond **7 days** for debugging.
- **Email templates & push templates**: retained permanently as part of the codebase (non-personal).

---

## 4. Database Backups
- Daily backups retained for **30 days**.
- Encrypted using AES-256.
- Accessible only to the infrastructure team.

---

## 5. Legal & Compliance
- Data may be retained longer if required by law or to comply with an investigation.
- Users may request data export or deletion in compliance with GDPR Article 15/17.

---

## 6. Developer Notes
- When designing new features, always consider data lifecycle.
- Default to **minimal retention** and **maximum user control**.
- Document retention choices in PRs that introduce new data models.

---

✅ **Summary:**  
We store the least amount of personal data necessary.  
Expired authentication artifacts are cleared automatically.  
Users always have the right to delete their data.
