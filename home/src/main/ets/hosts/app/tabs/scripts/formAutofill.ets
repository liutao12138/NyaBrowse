/**
 * Form autofill.
 *
 * Detects sign-in forms (`<form>` containing an `input[type=password]`) and:
 * 1. On load, restores the remembered account for the page's own origin from
 *    that origin's localStorage, and fills the matching text input.
 * 2. On submit, saves the account (the first non-password, non-hidden input
 *    in the form) so the next visit to the same origin is prefilled.
 *
 * Storage is the page's own localStorage — no ArkTS-side persistence needed,
 * and the account naturally scopes to the site's origin.
 *
 * The script is plain ES5 (runs inside the page's own JS engine, must survive
 * minification) and only DEFINES the helper; the heavy work runs when the
 * document is ready.
 */
export function formAutofillScript(): string {
  return `
(function() {
  if (window.__meowFormAutofillInstalled) return;
  window.__meowFormAutofillInstalled = true;

  var LS_KEY = '__meow_saved_account';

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
      if (el.value) return el; // Prefer an already-filled one.
      return el;
    }
    return null;
  }

  function restore() {
    try {
      var saved = '';
      try { saved = window.localStorage.getItem(LS_KEY) || ''; } catch (e) { return; }
      if (!saved) return;
      var form = findPasswordForm();
      if (!form) return;
      var acc = findAccountInput(form);
      if (acc) {
        acc.value = saved;
        // Fire an input event so frameworks (React/Vue) notice the change.
        try {
          var ev = new Event('input', { bubbles: true });
          acc.dispatchEvent(ev);
        } catch (e) {}
      }
    } catch (e) {}
  }

  function save() {
    try {
      var form = findPasswordForm();
      if (!form) return;
      var acc = findAccountInput(form);
      if (acc && acc.value) {
        try { window.localStorage.setItem(LS_KEY, acc.value); } catch (e) {}
      }
    } catch (e) {}
  }

  // Run on load (document may already be interactive).
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', restore);
  } else {
    restore();
  }

  // Save on any form submit (capture phase so we read before the page navigates).
  document.addEventListener('submit', save, true);

  // Expose for the ArkTS side / manual trigger.
  window.__meowFormAutofill = { restore: restore, save: save };
})();
`;
}