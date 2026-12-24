/**
 * Night mode auto toggle.
 *
 * When the `night_auto_toggle` setting (#96) is on, the app follows sunrise &
 * sunset: dark from dusk until dawn, light in between. The decision is
 * re-evaluated by the app in the background (see `refreshNightMode()`, which
 * is wired from `onLoadContent` in flows.ets and runs every minute), so a
 * running app switches exactly when the sun does, not only on the next launch.
 *
 * Sunrise / sunset are derived from the day-of-year and latitude: a standard
 * solar-noon approximation (day length = 12h +- 2.25h * sin(declination) *
 * tan(latitude)), which is accurate enough for a dark-mode switch without
 * pulling in a whole ephemeris library.
 */

import { AppStorageV2 } from '@kit.ArkUI';
import lazy { getMySettings } from '../../components/settings';
import lazy { meow, meowLevel } from '../utils/catsLogger';
import { getCreateMyApp } from '../../hosts/system/windows/scripts/helpers';
import { meowUiHost } from '../../hosts/system/windows/classes/meowUiHost';
import { meowManagedSettings } from '../../hosts/userdata/settings/classes/meowManagedSettings';

/** The latitude the solar approximation is computed against. Shanghai-ish. */
const DEFAULT_LATITUDE: number = 31.23;

/** How often `refreshNightMode()` re-checks the desired mode, in milliseconds. */
export const NIGHT_MODE_CHECK_INTERVAL_MS: number = 60 * 1000;

/**
 * Returns true if the app should be dark at the given time.
 * @param date The moment to evaluate.
 * @param latitude Latitude in degrees. Positive = north.
 * @returns true for night (dark), false for day (light).
 */
export function nightModeDesired(date: Date = new Date(), latitude: number = DEFAULT_LATITUDE): boolean {
  const now = date;
  const dayOfYear = Math.floor(
    (now.getTime() - new Date(now.getFullYear(), 0, 0).getTime()) / 86400000
  );
  const declination = 23.44 * Math.sin((2 * Math.PI / 365) * (dayOfYear - 81)); // Solar declination, degrees.
  const halfDaylight = 12 + 2.25 * Math.sin(declination * Math.PI / 180) * Math.tan(latitude * Math.PI / 180); // Hours.
  const sunrise = 12 - halfDaylight / 2;
  const sunset = 12 + halfDaylight / 2;
  const hour = now.getHours() + now.getMinutes() / 60;
  return hour < sunrise || hour > sunset; // Night: before sunrise or after sunset.
}

/**
 * Returns true if the manual dark window covers the given time.
 * The window runs from `from` (inclusive) to `to` (exclusive) and may wrap
 * past midnight (e.g. from 23 to 7 covers 23:00 - 06:59).
 * @param date The moment to evaluate.
 * @param from Start hour (0-23).
 * @param to End hour (0-23).
 * @returns true when dark.
 */
export function nightManualWindowCovers(date: Date, from: number, to: number): boolean {
  const h = date.getHours();
  if (from === to) {
    return false; // A zero-length window never covers.
  }
  if (from < to) {
    return h >= from && h < to; // Same-day window, e.g. 1 - 7.
  }
  return h >= from || h < to; // Wrapping window, e.g. 23 - 7.
}

/**
 * Applies the desired night mode when the setting is on. Call this on launch
 * and from the periodic refresh timer.
 *
 * Safe to call at any time: it no-ops while the settings are not loaded, and
 * no-ops (leaving the app on the system-driven mode) while the setting is off.
 */
export function refreshNightMode() {
  const mySettings: meowManagedSettings | undefined = AppStorageV2.connect(meowManagedSettings);
  if (!mySettings || !mySettings.ready) {
    return; // Settings not loaded yet; retry on the next tick.
  }
  const autoOn = mySettings.settingsData[96].value as boolean;
  const manualOn = mySettings.settingsData[105].value as boolean;
  if (!autoOn && !manualOn) {
    return; // Neither auto nor manual: the system color mode wins again.
  }
  // Manual window wins over the solar rule when both are on.
  let desiredDark: boolean;
  if (manualOn) {
    const from = mySettings.settingsData[106].value as number;
    const to = mySettings.settingsData[107].value as number;
    desiredDark = nightManualWindowCovers(new Date(), from, to);
  } else {
    desiredDark = nightModeDesired();
  }
  const myApp = getCreateMyApp();
  if (myApp.dark === desiredDark) {
    return; // Already there.
  }
  myApp.dark = desiredDark;
  for (const id of myApp.windowIds) {
    const myUi = AppStorageV2.connect(meowUiHost, `meowUiHost_${id}`);
    if (myUi) {
      myUi.updateWindowBackgroundColor();
    }
  }
  meow(`Night mode switched to ${desiredDark ? 'dark' : 'light'} (${manualOn ? 'manual window' : 'auto toggle'}).`, 'nightMode', meowLevel.INFO);
}