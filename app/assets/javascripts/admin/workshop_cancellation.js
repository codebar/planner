// Declarative confirmation guard for the admin workshop cancellation modal.
// Unlocks the destructive submit button only when the organiser types the
// exact confirmation phrase (e.g. "CANCEL 1234").
(function () {
  function syncForm(form) {
    if (!form) return;
    var expected = (form.dataset.cancelConfirmationExpected || '').trim();
    var input = form.querySelector('[data-cancel-confirmation-input]');
    var submit = form.querySelector('[data-cancel-confirmation-submit]');
    var feedback = form.querySelector('[data-cancel-confirmation-match]');
    if (!input || !submit) return;

    var matched = expected.length > 0 && input.value.trim() === expected;
    submit.disabled = !matched;

    if (feedback) {
      feedback.classList.toggle('d-none', !matched);
    }
  }

  function resetModal(modal) {
    var form = modal.querySelector('[data-cancel-confirmation]');
    if (!form) return;

    var input = form.querySelector('[data-cancel-confirmation-input]');
    if (input) input.value = '';
    syncForm(form);
  }

  document.addEventListener('input', function (event) {
    var input = event.target.closest('[data-cancel-confirmation-input]');
    if (!input) return;

    syncForm(input.closest('[data-cancel-confirmation]'));
  });

  document.addEventListener('shown.bs.modal', function (event) {
    var form = event.target.querySelector('[data-cancel-confirmation]');
    if (!form) return;

    syncForm(form);
    var reason = form.querySelector('[data-cancel-reason-input]');
    if (reason) reason.focus();
  });

  document.addEventListener('hidden.bs.modal', function (event) {
    resetModal(event.target);
  });
})();
