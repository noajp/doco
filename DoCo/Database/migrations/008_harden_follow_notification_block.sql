-- DoCo App: Follow / Notification / Block integrity hardening (SECURITY, server-enforced)
-- Applied live (3 cloud migrations); recorded here for history. Every rule is enforced by the
-- database so a malicious client cannot bypass it. Attacker-simulated (authenticated role)
-- verification results are noted per item.
--
-- Holes closed (all reproduced before the fix, then re-verified blocked):
--   (1) A client could follow a PRIVATE account with status='accepted' → instant approved
--       follower, seeing private posts with no approval.  (was: 'accepted' → now forced 'pending')
--   (2) Any signed-in user could INSERT arbitrary notifications (any recipient/type) → spam &
--       block-bypass.  (was: allowed → now RLS-rejected; only triggers create notifications)
--   (3) The follow target could UPDATE any column (repoint follower_id) → forged relationships.
--       (was: allowed → now raises "Only status may be updated")
--   (4) Block auto-unfollow was two sequential client DELETEs (non-atomic) → residual follows.
--       (now: a single AFTER INSERT trigger removes both directions + their notifications; before=2 → after=0)
--   (5) Follow-delete notification cleanup missed follow_accepted & was one-directional → orphans.
--   (6) Notification UPDATE had no column guard → row could be re-pointed. (now: only is_read)

-- =========================================================================================
-- (1) Force follow status from the TARGET's privacy, ignoring client-supplied status.
-- =========================================================================================
CREATE OR REPLACE FUNCTION public.enforce_follow_insert_status()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $function$
BEGIN
  IF (SELECT is_private FROM public.profiles WHERE id = NEW.following_id) IS TRUE THEN
    NEW.status := 'pending';
  ELSE
    NEW.status := 'accepted';
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_enforce_follow_insert_status ON public.follows;
CREATE TRIGGER trg_enforce_follow_insert_status
  BEFORE INSERT ON public.follows FOR EACH ROW EXECUTE FUNCTION public.enforce_follow_insert_status();

-- =========================================================================================
-- (3) follows UPDATE may only change status (Accept/Reject); pin identity columns.
-- =========================================================================================
CREATE OR REPLACE FUNCTION public.enforce_follow_update_rules()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $function$
BEGIN
  IF NEW.follower_id IS DISTINCT FROM OLD.follower_id
  OR NEW.following_id IS DISTINCT FROM OLD.following_id
  OR NEW.id IS DISTINCT FROM OLD.id
  OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Only status may be updated on a follow row';
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_enforce_follow_update ON public.follows;
CREATE TRIGGER trg_enforce_follow_update
  BEFORE UPDATE ON public.follows FOR EACH ROW EXECUTE FUNCTION public.enforce_follow_update_rules();

-- =========================================================================================
-- (2)+accept: make triggers the SOLE producer of follow notifications, then drop the client
--     INSERT policy. follow/follow_request come from create_follow_notification (INSERT);
--     follow_accepted now comes from this UPDATE trigger (pending -> accepted).
-- =========================================================================================
CREATE OR REPLACE FUNCTION public.create_follow_accept_notification()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $function$
BEGIN
  IF OLD.status = 'pending' AND NEW.status = 'accepted' AND NEW.follower_id <> NEW.following_id THEN
    INSERT INTO public.notifications (recipient_id, actor_id, type)
    VALUES (NEW.follower_id, NEW.following_id, 'follow_accepted');
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_on_follow_accepted ON public.follows;
CREATE TRIGGER trg_on_follow_accepted
  AFTER UPDATE ON public.follows FOR EACH ROW EXECUTE FUNCTION public.create_follow_accept_notification();

DROP POLICY IF EXISTS "Users can insert own notifications" ON public.notifications;

-- =========================================================================================
-- (4) Atomic server-side auto-unfollow on block (both directions) + notification cleanup.
-- =========================================================================================
CREATE OR REPLACE FUNCTION public.on_block_created()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $function$
BEGIN
  DELETE FROM public.follows
  WHERE (follower_id = NEW.blocker_id AND following_id = NEW.blocked_id)
     OR (follower_id = NEW.blocked_id AND following_id = NEW.blocker_id);
  DELETE FROM public.notifications
  WHERE type IN ('follow','follow_request','follow_accepted')
    AND ((actor_id = NEW.blocker_id AND recipient_id = NEW.blocked_id)
      OR (actor_id = NEW.blocked_id AND recipient_id = NEW.blocker_id));
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_on_block_created ON public.user_blocks;
CREATE TRIGGER trg_on_block_created
  AFTER INSERT ON public.user_blocks FOR EACH ROW EXECUTE FUNCTION public.on_block_created();

-- =========================================================================================
-- (5) On follow delete, remove follow/follow_request (to target) AND follow_accepted
--     (to follower) — both directions correctly, no orphans.
-- =========================================================================================
CREATE OR REPLACE FUNCTION public.remove_follow_notification()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $function$
BEGIN
  DELETE FROM public.notifications
  WHERE type IN ('follow','follow_request','follow_accepted')
    AND ((recipient_id = OLD.following_id AND actor_id = OLD.follower_id)
      OR (recipient_id = OLD.follower_id AND actor_id = OLD.following_id));
  RETURN OLD;
END;
$function$;
-- Bind the DELETE trigger explicitly (self-contained; collapses the pre-existing
-- on_follow_deleted into one canonical trigger on the updated function).
DROP TRIGGER IF EXISTS on_follow_deleted ON public.follows;
DROP TRIGGER IF EXISTS trg_remove_follow_notification ON public.follows;
CREATE TRIGGER trg_remove_follow_notification
  AFTER DELETE ON public.follows FOR EACH ROW EXECUTE FUNCTION public.remove_follow_notification();

-- =========================================================================================
-- (6) notification UPDATE may only flip is_read.
-- =========================================================================================
CREATE OR REPLACE FUNCTION public.enforce_notification_update_rules()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $function$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id
  OR NEW.recipient_id IS DISTINCT FROM OLD.recipient_id
  OR NEW.actor_id IS DISTINCT FROM OLD.actor_id
  OR NEW.type IS DISTINCT FROM OLD.type
  OR NEW.post_id IS DISTINCT FROM OLD.post_id
  OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Only is_read may be updated on a notification row';
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_enforce_notification_update ON public.notifications;
CREATE TRIGGER trg_enforce_notification_update
  BEFORE UPDATE ON public.notifications FOR EACH ROW EXECUTE FUNCTION public.enforce_notification_update_rules();

-- Trigger functions are invoked by the trigger mechanism regardless of EXECUTE grants, so
-- they must NOT be callable via /rest/v1/rpc. Revoke EXECUTE (closes lints 0028/0029 for the
-- SECURITY DEFINER ones; the plain ones already pin search_path above -> closes 0011).
REVOKE EXECUTE ON FUNCTION public.enforce_follow_insert_status()     FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_follow_update_rules()      FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.create_follow_accept_notification() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.on_block_created()                 FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.remove_follow_notification()       FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_notification_update_rules() FROM PUBLIC, anon, authenticated;

-- Data cleanup: purge any follow rows that already violate a block.
DELETE FROM public.follows f WHERE private.is_blocked_between(f.follower_id, f.following_id);
