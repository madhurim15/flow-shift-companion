/** Returns an action's stated minute duration, or the existing activity-based fallback. */
export const getDurationFromAction = (action: string): number => {
  const lowerAction = action.toLowerCase();
  const durationMatch = lowerAction.match(/\b(\d+)\s*-?\s*(?:minutes?|mins?)\b/i);

  if (durationMatch) {
    const minutes = Number.parseInt(durationMatch[1], 10);
    if (minutes > 0) return minutes * 60;
  }

  if (lowerAction.includes('timer') || lowerAction.includes('focused') || lowerAction.includes('work')) {
    return 600;
  }
  if (lowerAction.includes('breath') || lowerAction.includes('sit') || lowerAction.includes('quietly')) {
    return 120;
  }
  if (lowerAction.includes('write') || lowerAction.includes('list') || lowerAction.includes('draw')) {
    return 300;
  }

  return 300;
};