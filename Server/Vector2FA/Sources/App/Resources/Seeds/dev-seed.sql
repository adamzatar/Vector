-- dev-seed.sql
-- Seed data for local development of Vector2FA
-- Safe to run repeatedly; uses INSERT ... ON CONFLICT to avoid duplicates.

-- Demo user
INSERT INTO users (id, username, "appleUserID", status, "createdAt")
VALUES (
  '11111111-1111-1111-1111-111111111111',
  'demo_user',
  'apple-demo',
  'active',
  NOW()
)
ON CONFLICT (id) DO NOTHING;

-- Demo device for demo_user
INSERT INTO devices (id, "userID", "pubKeyDER", "apnsToken", "modelHash", "osHash", "trustLevel", "dcScore", "createdAt")
VALUES (
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  decode('AABBCC', 'hex'),
  'apns-demo-token',
  'demo-model',
  'demo-os',
  1,
  90,
  NOW()
)
ON CONFLICT (id) DO NOTHING;

-- Demo TOTP secret for demo_user
INSERT INTO totp_secrets (id, "userID", secret, "createdAt")
VALUES (
  '33333333-3333-3333-3333-333333333333',
  '11111111-1111-1111-1111-111111111111',
  'JBSWY3DPEHPK3PXP', -- "Hello!" in Base32
  NOW()
)
ON CONFLICT (id) DO NOTHING;

-- Demo session
INSERT INTO sessions (id, "accountID", token, "expiresAt", "createdAt")
VALUES (
  '44444444-4444-4444-4444-444444444444',
  '11111111-1111-1111-1111-111111111111',
  'dev-session-token',
  NOW() + interval '1 day',
  NOW()
)
ON CONFLICT (id) DO NOTHING;

-- Demo audit event
INSERT INTO audit_events (id, "userID", action, details, "createdAt")
VALUES (
  '55555555-5555-5555-5555-555555555555',
  '11111111-1111-1111-1111-111111111111',
  'seed',
  'Development seed inserted',
  NOW()
)
ON CONFLICT (id) DO NOTHING;
