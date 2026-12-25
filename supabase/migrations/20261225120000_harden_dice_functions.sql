-- Tighten request_dice_roll, complete_action and handle_new_user.
-- Function signatures are unchanged, so installed app versions keep working.

-- 1. request_dice_roll: per-user lock, local-day limit, input checks
CREATE OR REPLACE FUNCTION public.request_dice_roll(p_mood TEXT, p_action TEXT)
RETURNS JSON
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_tz TEXT;
  v_day_start TIMESTAMPTZ;
  v_next_reset TIMESTAMPTZ;
  v_today_rolls INTEGER;
  v_cooldown_expires TIMESTAMPTZ;
  v_dice_roll_id UUID;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'error', 'Not authenticated');
  END IF;

  IF coalesce(length(trim(p_mood)), 0) NOT BETWEEN 1 AND 50
     OR coalesce(length(trim(p_action)), 0) NOT BETWEEN 1 AND 500 THEN
    RETURN json_build_object('success', false, 'error', 'Invalid input');
  END IF;

  -- One dice request per user at a time, so parallel calls cannot pass the limit
  PERFORM pg_advisory_xact_lock(hashtextextended('dice:' || v_user_id::text, 0));

  SELECT timezone INTO v_tz FROM public.profiles WHERE id = v_user_id;
  v_tz := coalesce(v_tz, 'UTC');
  BEGIN
    v_day_start := date_trunc('day', now() AT TIME ZONE v_tz) AT TIME ZONE v_tz;
  EXCEPTION WHEN invalid_parameter_value THEN
    v_tz := 'UTC';
    v_day_start := date_trunc('day', now() AT TIME ZONE v_tz) AT TIME ZONE v_tz;
  END;
  v_next_reset := (date_trunc('day', now() AT TIME ZONE v_tz) + interval '1 day') AT TIME ZONE v_tz;

  -- Max 3 rolls per local day
  SELECT count(*) INTO v_today_rolls
  FROM public.dice_roll_usage
  WHERE user_id = v_user_id AND created_at >= v_day_start;

  IF v_today_rolls >= 3 THEN
    RETURN json_build_object(
      'success', false,
      'error', 'Daily limit reached',
      'remaining_rolls', 0,
      'resets_at', v_next_reset
    );
  END IF;

  -- 15 minutes between rolls (set by the column default)
  SELECT cooldown_expires_at INTO v_cooldown_expires
  FROM public.dice_roll_usage
  WHERE user_id = v_user_id
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_cooldown_expires > now() THEN
    RETURN json_build_object(
      'success', false,
      'error', 'Cooldown active',
      'cooldown_expires_at', v_cooldown_expires,
      'remaining_rolls', 3 - v_today_rolls
    );
  END IF;

  INSERT INTO public.dice_roll_usage (user_id, mood, action_suggested)
  VALUES (v_user_id, p_mood, p_action)
  RETURNING id INTO v_dice_roll_id;

  RETURN json_build_object(
    'success', true,
    'dice_roll_id', v_dice_roll_id,
    'remaining_rolls', 2 - v_today_rolls,
    'next_reset', v_next_reset
  );
END;
$$;

-- 2. complete_action: ownership, one completion per roll, sane durations, local-day streak
CREATE OR REPLACE FUNCTION public.complete_action(
  p_dice_roll_id UUID,
  p_planned_duration INTEGER,
  p_actual_duration INTEGER
)
RETURNS JSON
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_tz TEXT;
  v_today DATE;
  v_completion_type TEXT;
  v_last_date DATE;
  v_old_streak INTEGER;
  v_old_best INTEGER;
  v_streak INTEGER;
  v_best INTEGER;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'error', 'Not authenticated');
  END IF;

  -- Seconds: planned up to 4 hours, actual up to 24 hours
  IF p_planned_duration IS NULL OR p_planned_duration NOT BETWEEN 1 AND 14400
     OR p_actual_duration IS NULL OR p_actual_duration NOT BETWEEN 0 AND 86400 THEN
    RETURN json_build_object('success', false, 'error', 'Invalid duration');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('dice:' || v_user_id::text, 0));

  IF NOT EXISTS (
    SELECT 1 FROM public.dice_roll_usage
    WHERE id = p_dice_roll_id AND user_id = v_user_id
  ) THEN
    RETURN json_build_object('success', false, 'error', 'Dice roll not found');
  END IF;

  v_completion_type := CASE
    WHEN p_planned_duration <= 300 THEN 'small'
    WHEN p_planned_duration <= 1200 THEN 'medium'
    ELSE 'big'
  END;

  SELECT last_completion_date, current_streak, best_streak
  INTO v_last_date, v_old_streak, v_old_best
  FROM public.action_streaks
  WHERE user_id = v_user_id;

  -- A repeat (such as a double tap) succeeds but changes nothing
  IF EXISTS (
    SELECT 1 FROM public.action_completions
    WHERE dice_roll_id = p_dice_roll_id AND user_id = v_user_id
  ) THEN
    RETURN json_build_object(
      'success', true,
      'completion_type', v_completion_type,
      'current_streak', coalesce(v_old_streak, 0),
      'best_streak', coalesce(v_old_best, 0),
      'is_new_best', false
    );
  END IF;

  SELECT timezone INTO v_tz FROM public.profiles WHERE id = v_user_id;
  BEGIN
    v_today := (now() AT TIME ZONE coalesce(v_tz, 'UTC'))::date;
  EXCEPTION WHEN invalid_parameter_value THEN
    v_today := (now() AT TIME ZONE 'UTC')::date;
  END;

  INSERT INTO public.action_completions
    (user_id, dice_roll_id, planned_duration, actual_duration, completion_type)
  VALUES
    (v_user_id, p_dice_roll_id, p_planned_duration, p_actual_duration, v_completion_type);

  -- ">=" covers a stored date ahead of today after a timezone change
  v_streak := CASE
    WHEN v_last_date >= v_today THEN greatest(v_old_streak, 1)
    WHEN v_last_date = v_today - 1 THEN v_old_streak + 1
    ELSE 1
  END;
  v_best := greatest(coalesce(v_old_best, 0), v_streak);

  INSERT INTO public.action_streaks AS s
    (user_id, current_streak, best_streak, last_completion_date, total_completions)
  VALUES (v_user_id, v_streak, v_best, v_today, 1)
  ON CONFLICT (user_id) DO UPDATE SET
    current_streak = excluded.current_streak,
    best_streak = excluded.best_streak,
    last_completion_date = greatest(s.last_completion_date, excluded.last_completion_date),
    total_completions = s.total_completions + 1,
    updated_at = now();

  RETURN json_build_object(
    'success', true,
    'completion_type', v_completion_type,
    'current_streak', v_streak,
    'best_streak', v_best,
    'is_new_best', v_streak > 1 AND v_streak > coalesce(v_old_best, 0)
  );
END;
$$;

-- 3. handle_new_user: an existing profile no longer blocks signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, full_name)
  VALUES (NEW.id, NEW.email, NEW.raw_user_meta_data->>'full_name')
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

-- 4. Who may call them. PUBLIC must be revoked too: anon inherits from it.
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.request_dice_roll(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.complete_action(UUID, INTEGER, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_dice_roll(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_action(UUID, INTEGER, INTEGER) TO authenticated;

-- 5. These tables are now written only by the functions above.
--    The app reads them directly, so the SELECT policies stay.
DROP POLICY IF EXISTS "Users can create their own dice rolls" ON public.dice_roll_usage;
DROP POLICY IF EXISTS "Users can create their own completions" ON public.action_completions;
DROP POLICY IF EXISTS "Users can create their own streaks" ON public.action_streaks;
DROP POLICY IF EXISTS "Users can update their own streaks" ON public.action_streaks;
