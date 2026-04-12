-- Migration: 003_add_profiles_delete_policy_and_account_deletion
-- Purpose: Close data-residue gap during account deletion.
--
-- Problem this fixes:
--   Migration 001 enabled RLS on public.profiles but did NOT define a DELETE
--   policy. Under RLS, absence of a policy means an implicit deny, so the
--   client-side `deleteAccount()` call was silently returning 0-row-deleted
--   (no error, no effect). PII therefore persisted in profiles after the UI
--   reported "Account deletion completed successfully".
--
--   Additionally, deletion of the underlying auth.users row cannot be done
--   from a client JWT. An Edge Function running under service_role is now
--   responsible for the final `auth.admin.deleteUser(id)` call. Because
--   profiles.id has `ON DELETE CASCADE` against auth.users(id), cascading
--   from auth.users removes the profile automatically; the explicit DELETE
--   policy below is a defense-in-depth measure for any direct client
--   deletion attempts and for idempotent retries.

-- Allow a user to delete their own profile row (defense in depth).
-- Without this, RLS implicitly denies the DELETE.
DROP POLICY IF EXISTS "Users can delete their own profile" ON public.profiles;
CREATE POLICY "Users can delete their own profile" ON public.profiles
    FOR DELETE USING (auth.uid() = id);
