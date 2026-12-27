/**
 * Password autofill.
 *
 * Companion to formAutofill.ets (which remembers the account in the page's
 * own localStorage). This script handles the password half:
 *
 * 1. On load, if the page has a sign-in form, asks the ArkTS side (via the
 *    `__meowPasswordBridge` installed by antiHijack's bridge installer) for
 *    the stored credential of this origin and fills the password input.
 * 2. On submit, publishes the typed account + password to
 *    `window.__meowPasswordSubmit` so the ArkTS side can offer to save it.
 *
 * The script is plain ES5 (runs inside the page's own JS engine) and only
 * DEFINES helpers; the heavy work runs when the document is ready.
 */
export function passwordAutofillScript(): string {
  return `
(function() {
  if (window.__meowPasswordAutofillInstalled) return;
  window.__meowPasswordAutofillInstalled = true;

  function findPasswordForm() {
    var forms = document.querySelectorAll('form');
    for (var i = 0; i < forms.length; i++) {
      var f = forms[i];
      if (f.querySelector('input[type=password]')) return f;
    }
    return null;
  }

  function findAccountInput(form) {
    var inputs = form.querySelectorAll('input');
    for (var i = 0; i < inputs.length; i++) {
      var el = inputs[i];
      var type = (el.getAttribute('type') || 'text').toLowerCase();
      if (type === 'password' || type === 'hidden' || type === 'submit' || type === 'button' || type === 'image' || type === 'checkbox' || type === 'radio' || type === 'file') continue;
      if (el.value) return el;
      return el;
    }
    return null;
  }

  function fillPassword(form, pass) {
    var el = form.querySelector('input[type=password]');
    if (!el) return;
    el.value = pass;
    try {
      var ev = new Event('input', { bubbles: true });
      el.dispatchEvent(ev);
    } catch (e) {}
  }

  function restore() {
    try {
      var form = findPasswordForm();
      if (!form) return;
      var bridge = window.__meowPasswordBridge;
      if (!bridge || typeof bridge.get !== 'function') return;
      var cred = bridge.get(location.hostname || '');
      if (cred && cred.pass) {
        fillPassword(form, cred.pass);
      }
    } catch (e) {}
  }

  function publish() {
    try {
      window.__meowPasswordSubmitDebug = (window.__meowPasswordSubmitDebug || 0) + 1;
      var form = findPasswordForm();
      if (!form) return;
      var acc = findAccountInput(form);
      var pw = form.querySelector('input[type=password]');
      if (!pw || !pw.value) return;
      window.__meowPasswordSubmit = {
        user: (acc && acc.value) || '',
        pass: pw.value
      };
    } catch (e) {}
  }

  // Run on load (document may already be interactive).
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', restore);
    document.addEventListener('DOMContentLoaded', function() {
      try { window.__meowDsSeesPageMark2 = String(window.__meowPageMark2 || 'none'); } catch (e) { window.__meowDsSeesPageMark2 = 'throw'; }
    });
  } else {
    restore();
  }

  // Publish on any form submit (capture phase so we read before navigation).
  document.addEventListener('submit', publish, true);
  // Debug: mark that this script ran in the same world as the page.
  window.__meowPasswordScriptRan = (window.__meowPasswordScriptRan || 0) + 1;
  // Debug: write a localStorage marker from the injected (document-start) world.
  try { localStorage.setItem('__meowDsMark', 'ds'); } catch (e) {}
  // Debug: can the injected world see the page world's marker?
  try { window.__meowDsSeesPageMark = String(window.__meowPageMark2 || 'none'); } catch (e) { window.__meowDsSeesPageMark = 'throw'; }
  // Debug: can the injected world see the page's own DOM element?
  try { window.__meowDsSeesForm = String(!!document.getElementById('f')); } catch (e) { window.__meowDsSeesForm = 'throw'; }
  // Debug: can the injected world see the page script's localStorage marker?
  try { window.__meowDsSeesPageLoadMark = String(localStorage.getItem('__meowPageLoadMark') || 'null'); } catch (e) { window.__meowDsSeesPageLoadMark = 'throw'; }
  // Debug: read the page's own submit marker (set by login.html's listener).
  window.__meowPasswordPageMark = (function() {
    try {
      var el = document.getElementById('log');
      return el ? (el.textContent || '').substring(0, 20) : 'no-log';
    } catch (e) { return 'err'; }
  })();
  // Debug: also catch clicks on submit buttons (some engines swallow submit).
  document.addEventListener('click', function(e) {
    try {
      var t = e.target;
      if (t && (t.tagName === 'BUTTON' || t.type === 'submit')) {
        window.__meowPasswordClickDebug = (window.__meowPasswordClickDebug || 0) + 1;
      }
    } catch (err) {}
  }, true);

  // Expose for the ArkTS side / manual trigger.
  window.__meowPasswordAutofill = { restore: restore, publish: publish };
})();
`;
}