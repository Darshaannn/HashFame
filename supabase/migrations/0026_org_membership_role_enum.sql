-- 0026_org_membership_role_enum.sql
-- Extend public.membership_role in its own transaction before 0027 consumes the new values.
-- Legacy 'member' is retained for backward compatibility and treated as 'viewer'.

alter type public.membership_role add value if not exists 'manager';
alter type public.membership_role add value if not exists 'editor';
alter type public.membership_role add value if not exists 'viewer';
