import { supabase } from "@/integrations/supabase/client";

/** Saves the device timezone so daily limits and streaks follow the user's local day. */
export const syncTimezone = async (userId: string): Promise<void> => {
  const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  if (!timezone) return;

  const { error } = await supabase
    .from("profiles")
    .update({ timezone })
    .eq("id", userId);

  if (error) console.warn("Could not save timezone:", error.message);
};
