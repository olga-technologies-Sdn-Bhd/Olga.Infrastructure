# Member session deployment

Apply database migration 024_member_sessions.sql first. Core and NLP must use the same database and the runtime olga_dml_writer permission role. Neither API accepts X-Member-Id as authentication. Deploy both APIs and the session-enabled mobile client as one coordinated release; old clients must sign in again and cannot continue using header identity.

Core issues a seven-day opaque session after successful verified email/phone registration or lookup. Only its hash is stored. No signing key or additional identity provider is needed. Expiry requires sign-in; logout revokes the current session, and inactive/deleting accounts fail validation on every request. Admin Portal authentication remains workforce JWT-based; NLP internal evaluation additionally requires Olga.PlatformAdmin, its delegated scope and an active database admin principal.

Both APIs set transaction-local olga.actor_id from their verified caller; background jobs retain their existing attribution. Direct SQL and EF writes use audited transactions. Keep existing ETag and Idempotency-Key headers.

Validation is reserved for CI/deployment. Do not apply infrastructure or migrations just to inspect these changes.

CI verification (not run locally):

- Core repository: `dotnet test Olga.Core.slnx`
- NLP repository: `dotnet test Olga.Nlp.sln`
- Mobile app directory: `npm test -- --runInBand` and `npx tsc --noEmit`
- Migrated CI database, from the database directory: `psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/verify_member_sessions.sql`
