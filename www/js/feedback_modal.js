// www/js/feedback_modal.js
// Geri bildirim modalı istemci tarafı işlemleri

Shiny.addCustomMessageHandler('feedbackVisibility', function(data) {
  const panel = document.getElementById(data.id);
  if (!panel || panel.classList.contains('hidden') !== data.open) return;
  panel.classList.toggle('hidden', !data.open);
  if (data.open) {
    panel.tabIndex = -1;
    panel.acan = document.activeElement;
    panel.querySelector('.feedback-close-btn').focus();
  } else {
    if (panel.acan?.isConnected && !document.querySelector('.modal.in')) panel.acan.focus();
    panel.acan = null;
  }
});

$(document).on('keydown', '.feedback-modal-overlay', function(e) {
  if (e.originalEvent?.isComposing || e.isDefaultPrevented()) return;
  const kapat = this.querySelector('.feedback-close-btn');
  if (e.key === 'Escape') {
    e.preventDefault();
    e.stopPropagation();
    if (!e.originalEvent?.repeat) kapat.click();
  } else if (e.key === 'Tab') {
    const odaklar = Array.from(this.querySelectorAll('button, input, textarea, select, a[href], [tabindex="0"]'))
      .filter(d => d.tabIndex >= 0 && !d.disabled && d.getClientRects().length);
    const son = odaklar[odaklar.length - 1] || kapat;
    if (e.target === this || e.target === (e.shiftKey ? kapat : son)) {
      e.preventDefault();
      (e.shiftKey ? son : kapat).focus();
    }
  }
});

Shiny.addCustomMessageHandler('updateFeedbackTitle', function(data) {
  const titleEl = document.getElementById(data.ns);
  if (titleEl) {
    // Başlık düz metindir; HTML yorumlanmaz.
    titleEl.textContent = data.text || '';
  }
});

Shiny.addCustomMessageHandler('updateFeedbackTags', function(data) {
  const container = document.getElementById(data.target);
  if (container) {
    container.innerHTML = data.html;
  }
});

Shiny.addCustomMessageHandler('toggleFeedbackTag', function(data) {
  const buttons = document.querySelectorAll('.feedback-tag-btn[data-tag="' + data.tag + '"]');
  buttons.forEach(btn => {
    const secili = btn.classList.toggle('active');
    btn.setAttribute('aria-pressed', secili ? 'true' : 'false');
  });
});