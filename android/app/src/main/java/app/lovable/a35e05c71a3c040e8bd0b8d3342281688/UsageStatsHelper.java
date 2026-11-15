package app.lovable.a35e05c71a3c040e8bd0b8d3342281688;

import android.app.Activity;
import android.app.AppOpsManager;
import android.app.usage.UsageEvents;
import android.app.usage.UsageStatsManager;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

public class UsageStatsHelper {
  
  /**
   * Check if the app has Usage Stats permission using AppOps and UsageStatsManager fallback
   */
  public static boolean hasUsageStatsPermission(Context context) {
    int mode = AppOpsManager.MODE_ERRORED;
    boolean granted = false;

    try {
      AppOpsManager appOps = (AppOpsManager) context.getSystemService(Context.APP_OPS_SERVICE);
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        mode = appOps.unsafeCheckOpNoThrow(
          AppOpsManager.OPSTR_GET_USAGE_STATS,
          android.os.Process.myUid(),
          context.getPackageName()
        );
      } else {
        mode = appOps.checkOpNoThrow(
          AppOpsManager.OPSTR_GET_USAGE_STATS,
          android.os.Process.myUid(),
          context.getPackageName()
        );
      }
      granted = (mode == AppOpsManager.MODE_ALLOWED);
    } catch (Exception e) {
      mode = AppOpsManager.MODE_ERRORED;
    }

    if (!granted) {
      // Fallback: actually verify by reading recent events/stats over 24h
      try {
        UsageStatsManager usm = (UsageStatsManager) context.getSystemService(Context.USAGE_STATS_SERVICE);
        long end = System.currentTimeMillis();
        long begin = end - 24L * 60 * 60 * 1000;

        // 1) Try events: confirm there is at least 1 event in the last 24h
        boolean hasAnyEvent = false;
        try {
          UsageEvents events = usm.queryEvents(begin, end);
          if (events != null) {
            UsageEvents.Event ev = new UsageEvents.Event();
            if (events.hasNextEvent()) {
              events.getNextEvent(ev);
              hasAnyEvent = true;
            }
          }
        } catch (Exception ignored) {}

        // 2) Try usage stats list: confirm non-empty list in same window
        boolean hasAnyStat = false;
        try {
          java.util.List<android.app.usage.UsageStats> stats =
            usm.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, begin, end);
          hasAnyStat = (stats != null && !stats.isEmpty());
        } catch (Exception ignored) {}

        granted = hasAnyEvent || hasAnyStat;
        android.util.Log.i(
          "FlowLight",
          "hasUsageStatsPermission: appOpsMode=" + mode +
          ", fallbackAnyEvent=" + hasAnyEvent +
          ", fallbackAnyStat=" + hasAnyStat +
          ", granted=" + granted
        );
      } catch (Exception e) {
        android.util.Log.i(
          "FlowLight",
          "hasUsageStatsPermission: appOpsMode=" + mode + ", fallbackError=" + e.getMessage()
        );
        granted = false;
      }
    } else {
      android.util.Log.i("FlowLight", "hasUsageStatsPermission: appOpsMode=" + mode + ", granted=true");
    }

    return granted;
  }

  /**
   * Open Usage Access settings screen with fallbacks for different OEMs
   */
  public static void openUsageAccessSettings(Activity activity, Context ctx) {
    boolean onePlusOrOppo = "oneplus".equalsIgnoreCase(Build.MANUFACTURER)
      || "oppo".equalsIgnoreCase(Build.MANUFACTURER)
      || Build.MODEL.toLowerCase(java.util.Locale.ROOT).contains("oneplus");

    // OxygenOS/ColorOS works more reliably when the selected app is included in the request.
    if (onePlusOrOppo) {
      Intent appSpecificUsageSettings = new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS);
      appSpecificUsageSettings.setData(Uri.fromParts("package", ctx.getPackageName(), null));
      if (tryStartSettings(activity, ctx, appSpecificUsageSettings)) return;
    }

    Intent usageSettings = new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS);
    usageSettings.setData(Uri.fromParts("package", ctx.getPackageName(), null));
    if (tryStartSettings(activity, ctx, usageSettings)) return;

    // Some Android builds ignore a package URI for this action; retry the standard screen.
    if (tryStartSettings(activity, ctx, new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))) return;
    if (tryStartSettings(activity, ctx, new Intent(Settings.ACTION_SETTINGS))) return;

    // Last resort: app details, where users can reach Special app access manually.
    Intent appDetails = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
    appDetails.setData(Uri.fromParts("package", ctx.getPackageName(), null));
    tryStartSettings(activity, ctx, appDetails);
  }

  private static boolean tryStartSettings(Activity activity, Context ctx, Intent intent) {
    try {
      if (activity != null) {
        activity.startActivity(intent);
      } else {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        ctx.startActivity(intent);
      }
      return true;
    } catch (Exception e) {
      android.util.Log.w("FlowFocus", "Could not open settings action " + intent.getAction(), e);
      return false;
    }
  }

  /**
   * Get the currently foreground app package using UsageStatsManager
   */
  public static String getForegroundAppPackage(Context context) {
    try {
      UsageStatsManager usageStatsManager = 
        (UsageStatsManager) context.getSystemService(Context.USAGE_STATS_SERVICE);
      long endTime = System.currentTimeMillis();
      long startTime = endTime - 5000; // Last 5 seconds

      UsageEvents events = usageStatsManager.queryEvents(startTime, endTime);
      UsageEvents.Event event = new UsageEvents.Event();
      String foregroundApp = null;

      while (events.hasNextEvent()) {
        events.getNextEvent(event);
        if (event.getEventType() == UsageEvents.Event.MOVE_TO_FOREGROUND) {
          foregroundApp = event.getPackageName();
        }
      }

      return foregroundApp;
    } catch (Exception e) {
      return null;
    }
  }
}
