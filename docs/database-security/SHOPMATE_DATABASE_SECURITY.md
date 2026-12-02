# ShopMate Database Security

**Status:** Static SQL review complete. The migrations in this document have not been applied or live-tested in this environment.

**Last updated:** 2026-12-02

**Scope**

- `database/migrations/001_enforce_shop_owner_consistency.sql`
- `database/migrations/002_harden_owner_consistency_function_permissions.sql`
- `database/migrations/003_shopmate_rls_policies.sql`
- Matching rollback files under `database/rollbacks/`
- `database/backups/shopmate_schema_backup_2026-12-02.sql`

**Evidence basis**

- Migration and rollback SQL read in full.
- Schema backup read in full.
- No Supabase connection was made.
- No SQL was executed.
- No live query results are reported.

---

## 1. Overview

### 1.1 Architecture

ShopMate uses Supabase PostgreSQL with Supabase Auth as the identity source. The application data model is:

- `auth.users`: Supabase-managed identity table.
- `public.profiles`: one application profile per auth user.
- `public.shops`: one shop per owner. `shops.owner_user_id` is the canonical owner reference.
- `public.shop_members`: membership rows linking users to shops.

Supported roles and membership shape:

- One user owns at most one shop (`shops.owner_user_id` is `UNIQUE`).
- One shop has exactly one canonical owner membership.
- A user has at most one membership row (`shop_members.user_id` is `UNIQUE`).
- A shop can have multiple cashier memberships.
- `shop_members.role` is constrained to `owner` or `cashier`.
- The owner membership must remain active.

Security layers:

1. **Constraints and indexes** (pre-existing schema): primary keys, foreign keys, unique constraints, `role` check, and `one_owner_per_shop`.
2. **Owner consistency triggers** (migration 001): keep `shops.owner_user_id` and the owner membership row consistent, and protect the owner membership from client-side mutation.
3. **Function privilege hardening** (migration 002): remove direct `EXECUTE` on internal integrity functions from application-facing roles.
4. **Row Level Security policies** (migration 003): restrict row visibility and mutation for `authenticated` clients.
5. **Defense-in-depth trigger** (migration 003): block client changes to cashier identity fields that RLS cannot compare across old and new rows.

Identity model used by RLS:

- `auth.uid()` returns the current JWT user id.
- Policies apply to the `authenticated` role only.
- `anon` and `PUBLIC` have no policies and are denied by RLS.
- `service_role` bypasses RLS by design and is a trusted backend role.

### 1.2 Purpose of each migration

| Migration | Purpose |
|---|---|
| 001 | Enforce shop / owner membership consistency at the database level, including immediate owner-membership protection and deferred consistency checks. |
| 002 | Remove direct `EXECUTE` privileges on the five owner-consistency functions from `PUBLIC`, `anon`, `authenticated`, and `service_role`. |
| 003 | Install RLS policies for `profiles`, `shops`, and `shop_members`, plus two policy helpers and one cashier identity trigger. |

---

## 2. Migration History

### 2.1 Migration 001 — Owner consistency enforcement

**File:** `database/migrations/001_enforce_shop_owner_consistency.sql`

**Rollback:** `database/rollbacks/001_enforce_shop_owner_consistency_rollback.sql`

Migration 001 introduces one shared consistency function and five triggers:

- Verifies that every existing shop has exactly one owner membership.
- Verifies that the owner membership `user_id` matches `shops.owner_user_id`.
- Verifies that the owner membership is active.
- Prevents deleting the owner membership while the shop still exists.
- Prevents demoting, moving, or deactivating the owner membership.
- Allows an owner transfer only when `shops.owner_user_id` and the owner membership `user_id` are updated together in one transaction.

The migration does not modify tables, columns, existing constraints, `on_shop_created`, `add_shop_owner_as_member()`, or `handle_new_user()`.

### 2.2 Migration 002 — Owner consistency function permission hardening

**File:** `database/migrations/002_harden_owner_consistency_function_permissions.sql`

**Rollback:** `database/rollbacks/002_harden_owner_consistency_function_permissions_rollback.sql`

Migration 002 only changes function privileges. It revokes `EXECUTE` on five internal functions from:

- `PUBLIC`
- `anon`
- `authenticated`
- `service_role`

Ownership is not changed; `postgres` remains the owner. Trigger execution continues to work because PostgreSQL checks `EXECUTE` when a trigger is created, not on every trigger invocation.

The rollback restores the previously inspected ACL shape:

- `assert_shop_owner_consistent(UUID)` had no `PUBLIC` entry and was granted to `anon`, `authenticated`, and `service_role`.
- The other four functions had `PUBLIC` plus the same three role grants.

### 2.3 Migration 003 — RLS policies

**File:** `database/migrations/003_shopmate_rls_policies.sql`

**Rollback:** `database/rollbacks/003_shopmate_rls_policies_rollback.sql`

Migration 003:

- Preflights that RLS is already enabled on all three tables.
- Adds two policy helper functions and one trigger function.
- Adds 9 RLS policies across `profiles`, `shops`, and `shop_members`.
- Adds the `shopmate_protect_cashier_identity` trigger.
- Does not modify tables, columns, constraints, indexes, existing triggers, existing functions, migration 001 objects, or migration 002 ACLs.

The rollback drops only the 003 policies, the 003 trigger, and the 003 functions. It leaves RLS enabled and does not modify earlier migrations.

---

## 3. Verified RLS Policies

All 9 policies are verified by static inspection of migration 003.

- All are permissive policies (PostgreSQL default).
- All apply `TO authenticated`.
- No policy applies to `anon` or `PUBLIC`.
- `service_role` bypasses RLS and is not restricted by these policies.

### 3.1 `public.profiles`

| Policy | Command | Roles | Predicate | Intended permission |
|---|---|---|---|---|
| `shopmate_profiles_select_own` | `SELECT` | `authenticated` | `id = auth.uid()` | A user can read only their own profile row. |
| `shopmate_profiles_update_own` | `UPDATE` | `authenticated` | `USING`: `id = auth.uid()`; `WITH CHECK`: `id = auth.uid()` | A user can update only their own profile row, and cannot move the row to another user id. |

Deliberate omissions:

- No `INSERT` policy: `handle_new_user()` remains the only profile creator.
- No `DELETE` policy: clients cannot delete profile rows directly.

### 3.2 `public.shops`

| Policy | Command | Roles | Predicate | Intended permission |
|---|---|---|---|---|
| `shopmate_shops_select_member` | `SELECT` | `authenticated` | `owner_user_id = auth.uid() OR public.shopmate_is_shop_member(id)` | The canonical owner or an active member of that shop can read the shop row. |
| `shopmate_shops_insert_owner` | `INSERT` | `authenticated` | `WITH CHECK`: `owner_user_id = auth.uid()` | A user can create a shop only when they are the canonical owner. |
| `shopmate_shops_update_owner` | `UPDATE` | `authenticated` | `USING`: `owner_user_id = auth.uid()`; `WITH CHECK`: `owner_user_id = auth.uid()` | Only the canonical owner can update the shop, and `owner_user_id` cannot be changed from the client. |

Deliberate omission:

- No `DELETE` policy: authenticated clients cannot delete shops. Shop deletion is a trusted backend operation.

### 3.3 `public.shop_members`

| Policy | Command | Roles | Predicate | Intended permission |
|---|---|---|---|---|
| `shopmate_shop_members_select_member` | `SELECT` | `authenticated` | `public.shopmate_is_shop_member(shop_id)` | An active member can read membership rows only for their own shop. |
| `shopmate_shop_members_insert_owner_cashier` | `INSERT` | `authenticated` | `WITH CHECK`: `public.shopmate_is_shop_owner(shop_id) AND role = 'cashier' AND user_id <> auth.uid()` | Only the canonical owner can add a cashier membership, only with the `cashier` role, and never for themselves. |
| `shopmate_shop_members_update_owner_cashier` | `UPDATE` | `authenticated` | `USING`: `public.shopmate_is_shop_owner(shop_id) AND role = 'cashier'`; `WITH CHECK`: `public.shopmate_is_shop_owner(shop_id) AND role = 'cashier' AND user_id <> auth.uid()` | Only the canonical owner can update an existing cashier membership in their shop. |
| `shopmate_shop_members_delete_owner_cashier` | `DELETE` | `authenticated` | `public.shopmate_is_shop_owner(shop_id) AND role = 'cashier'` | Only the canonical owner can delete a cashier membership in their shop. |

Additional protection:

- The `shopmate_protect_cashier_identity` trigger blocks client changes to `id`, `shop_id`, `user_id`, or `role` on cashier membership rows.
- Owner membership rows are not writable through these policies.
- The automatic owner membership created by `on_shop_created` still works because `add_shop_owner_as_member()` is `SECURITY DEFINER` and bypasses RLS.

### 3.4 Effective access summary

| Actor | `profiles` | `shops` | `shop_members` |
|---|---|---|---|
| Shop owner | Own row only | Own shop (read/update), insert own shop | Read own shop; insert/update/delete cashier rows; cannot write owner row |
| Cashier | Own row only | Read shop if active member | Read memberships in own shop only |
| Unrelated authenticated user | Own row only | No access to another user's shop | No access to another shop's memberships |
| Anonymous | No access | No access | No access |
| `service_role` | Bypasses RLS | Bypasses RLS | Bypasses RLS |

---

## 4. Helper Functions and Permissions

### 4.1 Migration 003 helper functions

| Function | Signature | Language / volatility | Security | `search_path` | Row security | Owner | Verified EXECUTE permissions |
|---|---|---|---|---|---|---|---|
| `public.shopmate_is_shop_member` | `(UUID)` returns `boolean` | SQL, `STABLE` | `SECURITY DEFINER` | `''` | `off` | `postgres` | Revoked from `PUBLIC`, `anon`, `authenticated`, `service_role`; granted to `authenticated` only |
| `public.shopmate_is_shop_owner` | `(UUID)` returns `boolean` | SQL, `STABLE` | `SECURITY DEFINER` | `''` | `off` | `postgres` | Revoked from `PUBLIC`, `anon`, `authenticated`, `service_role`; granted to `authenticated` only |
| `public.shopmate_protect_cashier_identity` | `()` returns `trigger` | PL/pgSQL | `SECURITY DEFINER` | `''` | Default | `postgres` | Revoked from `PUBLIC`, `anon`, `authenticated`, `service_role`; invoked only as a trigger |

Notes:

- The two policy helpers must be executable by `authenticated` because they appear directly in RLS policy expressions evaluated for that role.
- The trigger function does not require runtime `EXECUTE`; it is invoked by the trigger, not by clients.
- All helper references to application tables are schema-qualified (`public.shop_members`, `public.shops`), and `auth.uid()` is schema-qualified.
- `SET row_security = off` makes a misconfigured function owner fail loudly instead of silently returning no rows. This assumes the functions are owned by a role that can bypass RLS, such as `postgres` in Supabase.

### 4.2 Migration 002 hardened functions

Migration 002 revoked `EXECUTE` from `PUBLIC`, `anon`, `authenticated`, and `service_role` on the following five functions. Ownership remains `postgres`.

| Function | Signature | Purpose | Original ACL nuance |
|---|---|---|---|
| `public.assert_shop_owner_consistent` | `(UUID)` returns `void` | Shared owner-consistency check | No `PUBLIC` entry; direct grants to `anon`, `authenticated`, `service_role` |
| `public.shops_owner_consistency_check` | `()` returns `trigger` | Deferred check after shop insert/update | `PUBLIC` plus direct grants to `anon`, `authenticated`, `service_role` |
| `public.shop_members_owner_consistency_check` | `()` returns `trigger` | Deferred check after owner-relevant membership changes | `PUBLIC` plus direct grants to `anon`, `authenticated`, `service_role` |
| `public.shop_members_prevent_owner_delete` | `()` returns `trigger` | Immediate protection against owner membership deletion | `PUBLIC` plus direct grants to `anon`, `authenticated`, `service_role` |
| `public.shop_members_prevent_owner_identity_change` | `()` returns `trigger` | Immediate protection against owner demotion, movement, or deactivation | `PUBLIC` plus direct grants to `anon`, `authenticated`, `service_role` |

### 4.3 Existing functions not modified

The following pre-existing functions are not modified by migrations 001, 002, or 003:

- `public.handle_new_user()`
- `public.add_shop_owner_as_member()`

Both are `SECURITY DEFINER` with an empty `search_path`, and both bypass RLS when invoked by their triggers.

---

## 5. Triggers

### 5.1 Baseline triggers (unchanged)

| Trigger | Table | Timing | Function | Purpose |
|---|---|---|---|---|
| `on_auth_user_created` | `auth.users` | `AFTER INSERT` | `public.handle_new_user()` | Create a profile after signup. |
| `on_shop_created` | `public.shops` | `AFTER INSERT` | `public.add_shop_owner_as_member()` | Create the owner membership row for a new shop. |

### 5.2 Migration 001 owner-consistency triggers

| Trigger | Table | Timing | Function | Purpose |
|---|---|---|---|---|
| `shops_owner_consistency_insert` | `public.shops` | `AFTER INSERT`, constraint, `DEFERRABLE INITIALLY DEFERRED` | `public.shops_owner_consistency_check()` | Verify owner consistency at `COMMIT` for new shops. |
| `shops_owner_consistency_update` | `public.shops` | `AFTER UPDATE`, constraint, `DEFERRABLE INITIALLY DEFERRED` | `public.shops_owner_consistency_check()` | Verify owner consistency at `COMMIT` after shop updates. |
| `shop_members_owner_consistency` | `public.shop_members` | `AFTER INSERT OR UPDATE OR DELETE`, constraint, `DEFERRABLE INITIALLY DEFERRED` | `public.shop_members_owner_consistency_check()` | Verify owner consistency at `COMMIT` after owner-relevant membership changes; cashier-only changes are ignored. |
| `shop_members_protect_owner_delete` | `public.shop_members` | `BEFORE DELETE` | `public.shop_members_prevent_owner_delete()` | Reject deleting the owner membership while the shop exists. |
| `shop_members_protect_owner_update` | `public.shop_members` | `BEFORE UPDATE OF role, shop_id, is_active` | `public.shop_members_prevent_owner_identity_change()` | Reject demoting, moving, or deactivating the owner membership. |

### 5.3 Migration 003 trigger

| Trigger | Table | Timing | Function | Verified status |
|---|---|---|---|---|
| `shopmate_protect_cashier_identity` | `public.shop_members` | `BEFORE UPDATE OF id, shop_id, user_id, role`, `FOR EACH ROW` | `public.shopmate_protect_cashier_identity()` | Created enabled: migration 003 uses `CREATE TRIGGER` with no `DISABLE` clause, so the PostgreSQL default is enabled (`tgenabled = 'O'`). Live `pg_trigger.tgenabled` was not queried in this report. |

Behavior:

- For JWT-backed clients (`auth.uid()` is not null), a cashier row cannot change `id`, `shop_id`, `user_id`, or `role`.
- Owner rows are skipped; migration 001 remains responsible for owner-row protection and owner transfer.
- Trusted sessions without a JWT (`service_role`, `postgres`) return early and can perform backend operations.

### 5.4 Trigger interaction review

- Migration 001 and 003 BEFORE UPDATE triggers act on disjoint row types (`owner` vs `cashier`), so they do not conflict.
- Cashier activation/deactivation remains allowed: `is_active` is not in the 003 trigger’s column list.
- The deferred consistency triggers run at `COMMIT`, after the immediate RLS and `BEFORE` trigger checks.
- The owner membership created by `on_shop_created` is still accepted because the function is `SECURITY DEFINER`.

---

## 6. Known Limitations

1. **Owner transfer is backend-only.**
   - Clients cannot change `shops.owner_user_id`; the `WITH CHECK` requires the new value to equal `auth.uid()`.
   - Clients cannot update or delete the owner membership row because the `shop_members` write policies require `role = 'cashier'`.
   - A transfer must be performed with `service_role` or a `postgres` session using the single-transaction shape documented in migration 001:
     - update `shops.owner_user_id`;
     - update the owner membership `user_id`;
     - ensure the final owner membership is active;
     - ensure the new owner is otherwise free of a membership row.

2. **Shop deletion is backend-only.**
   - Migration 003 deliberately creates no `DELETE` policy on `shops`.
   - Authenticated clients receive no rows for a shop delete.
   - `service_role` can still delete because it bypasses RLS.
   - Deleting a shop cascades to `shop_members`, so this remains a reviewed backend operation.

3. **Profiles are self-only.**
   - A user can read and update only their own `profiles` row.
   - Owners and cashiers cannot read coworker profile rows through the client.
   - A separate safe view or RPC would be required if the UI needs coworker names.

4. **`service_role` bypasses RLS.**
   - This is intentional for trusted backend work.
   - The `service_role` key must never be exposed to the mobile client or any untrusted environment.

5. **Table-level grants were not changed.**
   - Migration 003 adds RLS policies only.
   - RLS does not govern commands such as `TRUNCATE`, `REFERENCES`, or `TRIGGER`.
   - PostgREST does not expose those commands, but a direct database connection using an application role could use currently granted table privileges.
   - Tightening table grants is a separate, reviewed change.

6. **Live owner/cashier access behavior has not been tested.**
   - The policies, helpers, and triggers have been reviewed statically.
   - No live JWT, PostgREST, or role-switching tests have been executed.
   - The test plan in section 7 is prospective and its expected results are predictions, not recorded outcomes.

---

## 7. Future Functional Test Plan

### 7.1 Test actors

| Actor | Definition |
|---|---|
| Owner | Authenticated user who is `shops.owner_user_id` for Shop A and has the active owner membership. |
| Cashier | Authenticated user with an active `cashier` membership in Shop A. |
| Unrelated authenticated user | Authenticated user with no membership in Shop A (may own Shop B). |
| Anonymous | Request using the `anon` role / anon key with no user JWT. |

Optional supporting actors:

- Inactive cashier: cashier membership in Shop A with `is_active = false`.
- `service_role`: trusted backend session used only for separate backend-operation tests.

### 7.2 Suggested setup

- Create separate auth users for Owner, Cashier, unrelated user, and a second shop owner.
- Seed Shop A and Shop B.
- Seed an active cashier membership in Shop A.
- Seed an inactive cashier membership if the inactive path is in scope.
- Run the tests through PostgREST with real user JWTs, or through SQL with the role and JWT claims set for each actor.
- Record actual results separately; do not treat the expected column below as a test result.

### 7.3 Test cases

#### `profiles`

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| P-01 | Owner | `SELECT` | Own profile | Allowed; own row returned. |
| P-02 | Owner | `SELECT` | Cashier profile | Denied / zero rows. |
| P-03 | Cashier | `SELECT` | Own profile | Allowed; own row returned. |
| P-04 | Cashier | `SELECT` | Owner profile | Denied / zero rows. |
| P-05 | Unrelated authenticated | `SELECT` | Shop A owner profile | Denied / zero rows. |
| P-06 | Anonymous | `SELECT` | Any profile | Denied / zero rows. |
| P-07 | Owner | `UPDATE` | Own profile | Allowed. |
| P-08 | Owner | `UPDATE` | Cashier profile | Denied / zero rows. |
| P-09 | Cashier | `UPDATE` | Own profile | Allowed. |
| P-10 | Cashier | `UPDATE` | Owner profile | Denied / zero rows. |
| P-11 | Unrelated authenticated | `UPDATE` | Shop A profile | Denied / zero rows. |
| P-12 | Anonymous | `UPDATE` | Any profile | Denied / zero rows. |
| P-13 | Any authenticated | `INSERT` | `profiles` | Denied; no INSERT policy. |
| P-14 | Any authenticated | `DELETE` | Own or other profile | Denied; no DELETE policy. |

#### `shops`

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| S-01 | Owner | `SELECT` | Shop A | Allowed. |
| S-02 | Cashier | `SELECT` | Shop A | Allowed. |
| S-03 | Unrelated authenticated | `SELECT` | Shop A | Denied / zero rows. |
| S-04 | Anonymous | `SELECT` | Shop A | Denied / zero rows. |
| S-05 | Owner | `INSERT` | New shop with `owner_user_id = auth.uid()` | Allowed; owner membership created by trigger. |
| S-06 | Owner | `INSERT` | New shop with another user as owner | Denied by `WITH CHECK`. |
| S-07 | Cashier | `INSERT` | New shop with self as owner | Expected rollback when `on_shop_created` tries to insert the owner membership: the existing cashier membership conflicts with `shop_members.user_id` uniqueness. Confirm the error and that no shop persists. |
| S-08 | Unrelated authenticated | `INSERT` | New shop with self as owner | Allowed only if the user has no existing shop and no existing membership; otherwise blocked by `shops.owner_user_id` or `shop_members.user_id` uniqueness. Confirm the intended product rule. |
| S-09 | Anonymous | `INSERT` | New shop | Denied. |
| S-10 | Owner | `UPDATE` | Shop A details | Allowed. |
| S-11 | Owner | `UPDATE` | Shop A `owner_user_id` to another user | Denied by `WITH CHECK`. |
| S-12 | Cashier | `UPDATE` | Shop A | Denied / zero rows. |
| S-13 | Unrelated authenticated | `UPDATE` | Shop A | Denied / zero rows. |
| S-14 | Anonymous | `UPDATE` | Shop A | Denied. |
| S-15 | Owner | `DELETE` | Shop A | Denied; no DELETE policy. |
| S-16 | Cashier / unrelated / anonymous | `DELETE` | Shop A | Denied. |

#### `shop_members`

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| M-01 | Owner | `SELECT` | Shop A memberships | Allowed; owner and cashier rows visible. |
| M-02 | Cashier | `SELECT` | Shop A memberships | Allowed; rows in own shop only. |
| M-03 | Unrelated authenticated | `SELECT` | Shop A memberships | Denied / zero rows. |
| M-04 | Anonymous | `SELECT` | Shop A memberships | Denied / zero rows. |
| M-05 | Owner | `INSERT` | Cashier membership for another user in Shop A | Allowed. |
| M-06 | Owner | `INSERT` | Membership with `role = 'owner'` | Denied by policy. |
| M-07 | Owner | `INSERT` | Membership for self | Denied by `user_id <> auth.uid()`. |
| M-08 | Owner | `INSERT` | Cashier membership for Shop B | Denied; caller is not owner of Shop B. |
| M-09 | Cashier | `INSERT` | Any membership | Denied. |
| M-10 | Unrelated authenticated | `INSERT` | Shop A membership | Denied. |
| M-11 | Anonymous | `INSERT` | Any membership | Denied. |
| M-12 | Owner | `UPDATE` | Cashier membership `is_active` in Shop A | Allowed. |
| M-13 | Owner | `UPDATE` | Cashier membership `role` to `owner` | Denied by policy and trigger. |
| M-14 | Owner | `UPDATE` | Cashier membership `user_id` | Denied by trigger. |
| M-15 | Owner | `UPDATE` | Cashier membership `shop_id` to Shop B | Denied by trigger and policy. |
| M-16 | Owner | `UPDATE` | Owner membership row | Denied; policy only matches `role = 'cashier'`. |
| M-17 | Owner | `UPDATE` | Owner membership `is_active = false` | Denied; migration 001 trigger also rejects it. |
| M-18 | Cashier | `UPDATE` | Own cashier membership | Denied; caller is not the owner. |
| M-19 | Cashier | `UPDATE` | Another cashier membership | Denied. |
| M-20 | Unrelated authenticated | `UPDATE` | Shop A membership | Denied. |
| M-21 | Anonymous | `UPDATE` | Any membership | Denied. |
| M-22 | Owner | `DELETE` | Cashier membership in Shop A | Allowed. |
| M-23 | Owner | `DELETE` | Owner membership in Shop A | Denied; policy only matches cashier rows and migration 001 also protects it. |
| M-24 | Cashier | `DELETE` | Own or another cashier membership | Denied. |
| M-25 | Unrelated authenticated | `DELETE` | Shop A membership | Denied. |
| M-26 | Anonymous | `DELETE` | Any membership | Denied. |

#### Cross-shop access

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| X-01 | Owner of Shop B | `SELECT` | Shop A | Denied. |
| X-02 | Owner of Shop B | `SELECT` | Shop A memberships | Denied. |
| X-03 | Cashier of Shop A | `SELECT` | Shop B and its memberships | Denied. |
| X-04 | Owner of Shop B | `UPDATE` / `DELETE` | Shop A membership | Denied. |
| X-05 | Owner of Shop A | `UPDATE` | Cashier membership `shop_id` to Shop B | Denied by trigger and policy. |
| X-06 | Unrelated authenticated | `INSERT` | Membership in Shop A | Denied. |

#### Owner membership protection

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| O-01 | Owner | `UPDATE` | Owner membership `role` to `cashier` | Denied by policy and migration 001. |
| O-02 | Owner | `UPDATE` | Owner membership `is_active = false` | Denied by policy and migration 001. |
| O-03 | Owner | `UPDATE` | Owner membership `shop_id` | Denied by policy and migration 001. |
| O-04 | Owner | `DELETE` | Owner membership | Denied by policy and migration 001. |
| O-05 | Owner | `INSERT` | Second owner membership | Denied by policy and `one_owner_per_shop`. |
| O-06 | Cashier | `UPDATE` / `DELETE` | Owner membership | Denied. |
| O-07 | Unrelated authenticated | `UPDATE` / `DELETE` | Shop A owner membership | Denied. |

#### Anonymous baseline

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| A-01 | Anonymous | `SELECT` / `INSERT` / `UPDATE` / `DELETE` | `profiles` | Denied. |
| A-02 | Anonymous | `SELECT` / `INSERT` / `UPDATE` / `DELETE` | `shops` | Denied. |
| A-03 | Anonymous | `SELECT` / `INSERT` / `UPDATE` / `DELETE` | `shop_members` | Denied. |
| A-04 | Anonymous | RPC | `shopmate_is_shop_member` / `shopmate_is_shop_owner` | Denied; `EXECUTE` not granted to `anon`. |

#### Trusted backend (separate, staging only)

These are not client-access tests and must not be performed against production without a reviewed runbook.

| ID | Actor | Operation | Target | Expected outcome |
|---|---|---|---|---|
| B-01 | `service_role` | Owner transfer | Shop A | Allowed by RLS bypass; must satisfy migration 001 consistency at `COMMIT`. |
| B-02 | `service_role` | Shop deletion | Shop A | Allowed by RLS bypass; cascade removes memberships. |
| B-03 | `service_role` | RLS-protected reads/writes | All tables | Bypasses RLS by design. |

### 7.4 Required assertions for every case

- Record the exact actor identity and JWT/role used.
- Record the exact request and HTTP status or SQL outcome.
- Confirm denied operations return zero rows rather than leaking other shops' data.
- Confirm failed writes do not leave partial rows.
- Re-run the deferred owner-consistency check by verifying every seeded shop still has exactly one active owner membership after the test batch.
- Do not reuse a production database for destructive or `service_role` tests.

---

## 8. Verification Status

### 8.1 Verified database metadata

Verified from project evidence and the schema backup:

- RLS is enabled on `public.profiles`, `public.shops`, and `public.shop_members`.
- Before migration 003, those tables had no RLS policies.
- `shops.owner_user_id` is `NOT NULL` and `UNIQUE`, referencing `auth.users(id)` with `ON DELETE RESTRICT`.
- `shop_members.user_id` is `NOT NULL` and `UNIQUE`.
- `shop_members (shop_id, user_id)` is `UNIQUE`.
- `shop_members.shop_id` references `shops(id)` with `ON DELETE CASCADE`.
- `shop_members.role` is `TEXT` with a check constraint allowing only `owner` or `cashier`.
- `shop_members.is_active` is `BOOLEAN NOT NULL DEFAULT true`.
- `one_owner_per_shop` is a partial unique index on `shop_members(shop_id)` where `role = 'owner'`.
- Existing triggers `on_auth_user_created` and `on_shop_created` are present in the schema backup.
- Migration 001 / 002 / 003 files and their rollback files exist in the repository.

### 8.2 Static SQL review

Completed:

- All three migrations and all three rollbacks were read in full.
- Migration 003 preflight, helper functions, trigger, policies, and rollback object lists were reviewed.
- RLS recursion paths between `shops` and `shop_members` were checked; the `SECURITY DEFINER` plus `row_security = off` helpers break the cycle.
- Cross-shop predicates and owner-only write predicates were checked.
- Helper ownership, `SECURITY DEFINER`, `search_path`, and `EXECUTE` grants were checked.
- Compatibility with migration 001 triggers and migration 002 ACLs was checked.
- Rollback scope and ordering were checked.
- No SQL syntax or transaction-safety defects were found by static inspection.

Limitations of static review:

- Static inspection is not a substitute for applying the migration in a disposable environment.
- Static inspection cannot detect differences between the repository files and the target database’s actual grants, ownership, or pre-existing policies.

### 8.3 Untested live application behavior

Not tested:

- Migrations were not applied to any database from this environment.
- No Supabase connection was made.
- No `pg_policies`, `pg_proc`, `pg_trigger`, or ACL queries were executed.
- `shopmate_protect_cashier_identity.tgenabled` was not queried live; its enabled status is inferred from the `CREATE TRIGGER` statement.
- No owner, cashier, unrelated-user, anonymous, or `service_role` request was executed.
- No PostgREST endpoint or Supabase client call was exercised.
- No mobile application flow was tested.
- All expected outcomes in section 7 are planned assertions, not recorded results.

### 8.4 Pre-apply checklist

Before applying migration 003 to a real environment:

1. Confirm RLS is enabled on all three tables.
2. Confirm no pre-existing policies exist for `profiles`, `shops`, or `shop_members`.
3. Confirm no unrelated objects use the `shopmate_*` names.
4. Apply as `postgres` or an equivalent role that can own the functions and bypass RLS.
5. Confirm the application no longer relies on client-side owner transfer or client-side shop deletion.
6. Decide whether table-level grants need a separate hardening migration.
7. Apply in a disposable or staging environment and execute the test plan before production.

---

## Migration 003 — Final Security Verification (2026-12-02)

This section records the final verification results supplied by the user for Migration 003. OpenCode did not connect to Supabase, execute SQL, apply the migration, or run the rollback while producing this documentation update. The results below are separated into OpenCode's static SQL review and the user-supplied live Supabase verification.

### Static SQL review (performed by OpenCode)

| Check | Verdict | Notes |
|---|---:|---|
| Migration 003 creates 9 policies for `profiles`, `shops`, and `shop_members` | PASS | Policy names, commands, roles, `USING`, and `WITH CHECK` clauses were read from `database/migrations/003_shopmate_rls_policies.sql`. |
| Migration 003 creates 3 helper functions | PASS | `shopmate_is_shop_member(UUID)`, `shopmate_is_shop_owner(UUID)`, and `shopmate_protect_cashier_identity()` are defined in the migration. |
| Cashier identity protection trigger is created enabled | PASS | `shopmate_protect_cashier_identity` is created with `CREATE TRIGGER`; the SQL contains no `DISABLE` clause. |
| Migration 003 requires RLS before apply | PASS | The preflight block checks `relrowsecurity` for `profiles`, `shops`, and `shop_members` before creating policies. |
| Rollback removes only Migration 003 objects | PASS | `database/rollbacks/003_shopmate_rls_policies_rollback.sql` drops only the 9 `shopmate_*` policies, the `shopmate_protect_cashier_identity` trigger, and the 3 Migration 003 functions. It does not disable RLS, modify tables/constraints/indexes, or reference Migration 001/002 objects. |
| Rollback dependency safety | PASS | Drops use `IF EXISTS`, no `CASCADE`, and policies are dropped before helper functions. The rollback was not executed. |

### Live Supabase verification (results supplied by the user)

| Check | Supplied result | Verdict |
|---|---|---:|
| RLS on `public.profiles` | Enabled | PASS |
| RLS on `public.shops` | Enabled | PASS |
| RLS on `public.shop_members` | Enabled | PASS |
| 9 expected RLS policies | All 9 exist | PASS |
| Live policy `USING` / `WITH CHECK` expressions | Match the Migration 003 SQL | PASS |
| `public.shopmate_is_shop_member(UUID)` | Owner `postgres`; `SECURITY DEFINER` enabled | PASS |
| `public.shopmate_is_shop_owner(UUID)` | Owner `postgres`; `SECURITY DEFINER` enabled | PASS |
| `public.shopmate_protect_cashier_identity()` | Owner `postgres`; `SECURITY DEFINER` enabled | PASS |
| Both policy helpers | Empty `search_path`; `row_security=off`; `EXECUTE` granted only to `authenticated` apart from `postgres` ownership | PASS |
| Trigger function | Empty `search_path`; no direct `EXECUTE` grant to `PUBLIC`, `anon`, `authenticated`, or `service_role` | PASS |
| `shopmate_protect_cashier_identity` trigger | Exists on `public.shop_members`; enabled (`tgenabled = 'O'`) | PASS |
| Migration history table | Not found; historical application time cannot be confirmed | NOT VERIFIED |

The 9 policies covered by the supplied live policy-expression verification are:

| Table | Policy | Command |
|---|---|---|
| `profiles` | `shopmate_profiles_select_own` | SELECT |
| `profiles` | `shopmate_profiles_update_own` | UPDATE |
| `shops` | `shopmate_shops_select_member` | SELECT |
| `shops` | `shopmate_shops_insert_owner` | INSERT |
| `shops` | `shopmate_shops_update_owner` | UPDATE |
| `shop_members` | `shopmate_shop_members_select_member` | SELECT |
| `shop_members` | `shopmate_shop_members_insert_owner_cashier` | INSERT |
| `shop_members` | `shopmate_shop_members_update_owner_cashier` | UPDATE |
| `shop_members` | `shopmate_shop_members_delete_owner_cashier` | DELETE |

No differences between the live policy expressions and the Migration 003 SQL were reported in the supplied results.

### Final verification disposition

- **Migration 003 database state:** PASS, based on the user-supplied live Supabase verification results.
- **Migration 003 rollback scope:** PASS by static SQL review only; rollback was not executed by OpenCode.
- **Migration history:** NOT VERIFIED; the migration history table was not found, so the historical application time cannot be confirmed.
- **OpenCode database actions:** None. No Supabase connection, SQL execution, migration application, or rollback execution occurred during this documentation update.

### Remaining limitations and risks

1. **Live verification results are user-supplied.** OpenCode did not independently execute the verification queries or connect to Supabase.
2. **Migration history remains unconfirmed.** A migration history table was not found, so the exact time Migration 003 was applied cannot be established from the supplied results.
3. **Functional access behavior remains untested by OpenCode.** The plan in section 7 is still prospective; no owner, cashier, unrelated-user, anonymous, or `service_role` request was executed by OpenCode.
4. **`service_role` bypasses RLS by design.** The service-role key must remain backend-only and must never be exposed to the mobile client.
5. **Table-level grants were not changed by Migration 003.** Commands not governed by RLS, such as `TRUNCATE`, `REFERENCES`, and `TRIGGER`, were not hardened by this migration.
6. **Owner transfer and shop deletion remain backend-only.** Clients are not granted owner-transfer or shop-deletion paths by Migration 003.
7. **Profiles remain self-only.** Coworker profile reads are not provided by the current policies.

---

## Appendix A — Migration and rollback file index

| Type | Path |
|---|---|
| Migration 001 | `database/migrations/001_enforce_shop_owner_consistency.sql` |
| Rollback 001 | `database/rollbacks/001_enforce_shop_owner_consistency_rollback.sql` |
| Migration 002 | `database/migrations/002_harden_owner_consistency_function_permissions.sql` |
| Rollback 002 | `database/rollbacks/002_harden_owner_consistency_function_permissions_rollback.sql` |
| Migration 003 | `database/migrations/003_shopmate_rls_policies.sql` |
| Rollback 003 | `database/rollbacks/003_shopmate_rls_policies_rollback.sql` |
| Schema backup | `database/backups/shopmate_schema_backup_2026-12-02.sql` |

## Appendix B — Object inventory

### Functions

| Function | Source migration |
|---|---|
| `public.assert_shop_owner_consistent(UUID)` | 001 |
| `public.shops_owner_consistency_check()` | 001 |
| `public.shop_members_owner_consistency_check()` | 001 |
| `public.shop_members_prevent_owner_delete()` | 001 |
| `public.shop_members_prevent_owner_identity_change()` | 001 |
| `public.shopmate_is_shop_member(UUID)` | 003 |
| `public.shopmate_is_shop_owner(UUID)` | 003 |
| `public.shopmate_protect_cashier_identity()` | 003 |

### Policies

| Policy | Table | Command |
|---|---|---|
| `shopmate_profiles_select_own` | `profiles` | SELECT |
| `shopmate_profiles_update_own` | `profiles` | UPDATE |
| `shopmate_shops_select_member` | `shops` | SELECT |
| `shopmate_shops_insert_owner` | `shops` | INSERT |
| `shopmate_shops_update_owner` | `shops` | UPDATE |
| `shopmate_shop_members_select_member` | `shop_members` | SELECT |
| `shopmate_shop_members_insert_owner_cashier` | `shop_members` | INSERT |
| `shopmate_shop_members_update_owner_cashier` | `shop_members` | UPDATE |
| `shopmate_shop_members_delete_owner_cashier` | `shop_members` | DELETE |

### Triggers

| Trigger | Source migration |
|---|---|
| `on_auth_user_created` | Pre-existing schema |
| `on_shop_created` | Pre-existing schema |
| `shops_owner_consistency_insert` | 001 |
| `shops_owner_consistency_update` | 001 |
| `shop_members_owner_consistency` | 001 |
| `shop_members_protect_owner_delete` | 001 |
| `shop_members_protect_owner_update` | 001 |
| `shopmate_protect_cashier_identity` | 003 |
