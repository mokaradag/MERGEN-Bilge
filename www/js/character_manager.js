// www/js/character_manager.js
// Açıklama: Ayarlar > Persona avatar satırında seçili personayı işaretler.
// Persona tanıtım metni sunucudan (uiOutput) gelir; burada yalnızca düğme
// durumu eşitlenir.

(function () {
  'use strict';

  function isaretle(data) {
    var secili = data && data.character;
    document.querySelectorAll('.character-btn[data-character]').forEach(function (btn) {
      var etkin = btn.getAttribute('data-character') === secili;
      btn.classList.toggle('active', etkin);
      btn.setAttribute('aria-pressed', etkin ? 'true' : 'false');
    });
  }

  function kaydet() {
    window.Shiny.addCustomMessageHandler('updateCharacterButtons', isaretle);
  }

  if (window.Shiny && typeof window.Shiny.addCustomMessageHandler === 'function') {
    kaydet();
  } else if (window.jQuery) {
    window.jQuery(document).one('shiny:connected', kaydet);
  }
})();
