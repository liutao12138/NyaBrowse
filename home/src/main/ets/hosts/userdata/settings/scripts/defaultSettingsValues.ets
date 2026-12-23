import { getRandomEmoticon } from "../../../../catstypicalframework/utils/meow";
import { UnifiedButtonsType } from "../../../../components/constants";

/**
 * Default user agents in a specified string format.
 * @returns Firefox, Chrome and Edge.
 * @example 'Firefox Windows 132\nMozilla/5.0 (Windows NT 10.0; Win64; x64; rv:132.0) Gecko/20100101 Firefox/132.0'
 * */
export function defaultUserAgents() {
  let result = [
    "HW Browser 132\nMozilla/5.0 (PC; OpenHarmony 6.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36 ArkWeb/6.0.0.107 HuaweiBrowser/233.1.9.311",
    "Firefox NT 132\nMozilla/5.0 (Windows NT 10.0; Win64; x64; rv:132.0) Gecko/20100101 Firefox/132.0",
    "Edge NT 132\nMozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36 Edg/130.0.0.0",
    "Chrome NT 132\nMozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36",
    "Chrome Android 132\nMozilla/5.0 (Linux; Android 12; ALN-AL80 Build/5.0.0.107) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Mobile Safari/537.36",
  ];
  return result.join("\n");
}

/**
 * The default name of a window.
 * @returns 'Foxy Meowy Dodgy! Welcome to a new window!'
 * */
export function defaultNewWindowName(): string {
  return getRandomEmoticon();
}

/**
 * Preset search engines in a specified string format.
 * @returns Baidu and Google.
 * @example 'Bing\nhttps://www.cn.bing.com/search?q=%s'
 * */
export function presetSearchEngines() {
  let result = [
    "Baidu\nhttps://www.baidu.com/s?wd=%s",
    "Google\nhttps://www.google.com/search?q=%s",
  ];
  return result.join("\n");
}

/**
 * The single default search engine.
 * @returns 'https://bing.com/search?q=%s'
 * */
export function defaultSearchEngine() {
  return 'https://bing.com/search?q=%s';
}

// Defaults for the button system.

export function defaultButtonsControl() {
  return [UnifiedButtonsType.BACKWARD, UnifiedButtonsType.FORWARD, UnifiedButtonsType.REFRESH, UnifiedButtonsType.HOME].join('\n');
}

export function defaultButtonsAddressBarOnFocus() {
  return [UnifiedButtonsType.GO].join('\n');
}

export function defaultButtonsAddressBar() {
  // ADDRESS_KEYWORD_SWITCH (link-style search-keyword toggle) dropped per user
  // request; still reachable from the button manager.
  return [UnifiedButtonsType.ADDRESS_KEYWORD_EXPAND, UnifiedButtonsType.RE_SEARCH].join('\n');
}

export function defaultButtonsTitle() {
  // Pure-browser style minimal title bar: only tabs (with count badge) and the
  // menu live here. Back/Forward stay on the left; refresh/home moved into the
  // More panel to save space. New tab lives in the tab manager row.
  return [UnifiedButtonsType.TABS, UnifiedButtonsType.MORE].join('\n');
}

/**
 * Returns the default buttons set up for More Panel. Contains no meowButtonsType.EXTENSIONS.
 * Slimmed down to the core actions only; extension-ish buttons (ad blocker, dark mode,
 * save page) were removed from the UI per user request - they stay reachable from
 * Settings > Advanced. New tab / incognito are NOT here on purpose: the tab switcher
 * sheet owns them. NOTE: the rendered panel is fixed by `compactMoreButtons` in
 * Index.ets (buttonsOverride), so this only feeds new installs and the button manager.
 * @returns The set up array.
 */
export function defaultButtonsMore() {
  return [
    UnifiedButtonsType.BOOKMARKS, UnifiedButtonsType.HISTORIES, UnifiedButtonsType.DOWNLOADS,
    UnifiedButtonsType.VPN, UnifiedButtonsType.SETTINGS
  ].join('\n');
}

/**
 * These buttons are a bit different from the traditional meowButtons. They are used in the sidebar.
 * @returns A series of buttons.
 */
export function defaultButtonsSidebar() {
  return [
    '\n' + UnifiedButtonsType.BOOKMARKS,
    '\n' + UnifiedButtonsType.HISTORIES,
    '\n' + UnifiedButtonsType.SCRATCHING_BOARD,
    '\n' + UnifiedButtonsType.DOWNLOADS
  ].join('\n');
}
