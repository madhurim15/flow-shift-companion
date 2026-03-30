

## Plan to Fix All 3 Issues

### Fix 1: Prevent Duplicate Daily Reminders Firing at Once

**File: `DailyReminderScheduler.java`**
1. Add a check in `scheduleAllReminders()` to see if reminders were already scheduled today
2. Use SharedPreferences to track when reminders were last scheduled
3. Only reschedule if it's a new day or if explicitly requested
4. Add unique request codes that include the date to prevent stale alarms

**File: `SystemMonitoringService.java`**
1. Check if daily reminders are already scheduled before calling `scheduleAllReminders()`
2. Only call on first start, not on every service restart

### Fix 2: Improve Usage Access Permission for OnePlus/OxygenOS Devices

**File: `UsageStatsHelper.java`**
1. Add detection for OnePlus/OxygenOS devices
2. For these devices, show user-friendly instructions first explaining the multi-step process
3. Add fallback to open "Special app access" page directly which is more reliable on OxygenOS
4. Consider adding an intent to open the specific package's usage access settings: `Settings.ACTION_USAGE_ACCESS_SETTINGS` with package URI

**File: `src/components/MonitoringStatus.tsx`**
1. Add specific guidance text for OnePlus/Samsung users explaining the extra steps
2. Add a "Troubleshooting" section with common fixes

### Fix 3: Parse All Duration Values from Action Messages

**File: `src/pages/Index.tsx` - `getDurationFromAction()` function**
1. Use a regex to extract ANY number followed by "min" or "mins"
2. Parse the extracted number and convert to seconds
3. This will correctly handle 3 mins, 7 mins, or any other duration

**Updated logic:**
```javascript
const getDurationFromAction = (action: string): number => {
  // Use regex to find any number followed by min/mins
  const match = action.match(/(\d+)\s*min/i);
  if (match) {
    const minutes = parseInt(match[1], 10);
    return minutes * 60; // Convert to seconds
  }
  // ... existing fallback logic
  return 300; // Default 5 minutes
};
```

### Expected Results After Fix:
✅ Daily reminders will only fire once each at their scheduled times
✅ Better guidance and fallback for OnePlus/OxygenOS permission flow
✅ Timer duration will match the action message (7 mins = 07:00 timer)

