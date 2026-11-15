import { describe, expect, it } from 'bun:test';
import { getDurationFromAction } from '../src/utils/actionDuration';

describe('getDurationFromAction', () => {
  it.each([
    ['Take a 7 mins breathing break', 420],
    ['Try this 3-minute stretch', 180],
  ])('uses the minutes stated in the action: %s', (action, expectedSeconds) => {
    expect(getDurationFromAction(action)).toBe(expectedSeconds);
  });
});