// www/js/feedback_modal.js
// Geri bildirim modalı istemci tarafı işlemleri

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