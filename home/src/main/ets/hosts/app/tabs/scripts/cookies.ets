import lazy { thirdPartyCookies } from "../settings";
import lazy { getMySettings } from "../../../../components/settings";
import lazy { webview } from "@kit.ArkWeb";

/**
 * Apply App settings on third-party cookies.
 *
 * Privacy #112 (cookie isolation): when on, third-party cookies are rejected
 * regardless of the user's third-party-cookie switch, so a site cannot track
 * the user across other origins.
 */
export function applyThirdPartyCookies() {
  const isolate = getMySettings().settingsData[112].value as boolean;
  webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(isolate ? false : thirdPartyCookies());
}
