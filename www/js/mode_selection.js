// www/js/mode_selection.js
// Dosya Yolu: www/js/mode_selection.js
// Açıklama: Ayarlar > Persona bölümündeki deneyim modu seçeneklerini yönetir.
// Seçenekler role="radio" düğmelerdir; seçim yalnızca geçici olarak sunucuya
// bildirilir, "Ayarları Kaydet" ile uygulanır. Açılıştaki deneyim modu ekranı
// startup_mode_screen.js tarafından yönetilir.

(function () {
  'use strict';

  var MODLAR = ['odak', 'denge', 'kesif'];

  // Seçili kartı, erişilebilir durumunu ve sekme sırasını eşitler (sunucuya bildirmez).
  function isaretle(mode) {
    document.querySelectorAll('.settings-mode-container .mode-card').forEach(function (kart) {
      var secili = kart.getAttribute('data-mode') === mode;
      kart.classList.toggle('selected', secili);
      kart.setAttribute('aria-checked', secili ? 'true' : 'false');
      kart.tabIndex = secili ? 0 : -1;
    });
  }

  function sec(mode) {
    if (MODLAR.indexOf(mode) === -1) return;
    isaretle(mode);
    if (window.Shiny && typeof window.Shiny.setInputValue === 'function') {
      window.Shiny.setInputValue('settings_kisisel_module-experience_mode_changed', {
        mode: mode,
        source: 'settings',
        timestamp: Date.now()
      }, { priority: 'event' });
    }
  }

  document.addEventListener('click', function (olay) {
    var kart = olay.target.closest ? olay.target.closest('.settings-mode-container .mode-card') : null;
    if (kart) sec(kart.getAttribute('data-mode'));
  });

  // Radyo grubu klavye düzeni: ok tuşları seçimi komşu seçeneğe taşır.
  document.addEventListener('keydown', function (olay) {
    var kart = olay.target.closest ? olay.target.closest('.settings-mode-container .mode-card') : null;
    if (!kart) return;
    var yon = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[olay.key];
    if (!yon) return;
    olay.preventDefault();
    var kartlar = Array.prototype.slice.call(kart.parentNode.querySelectorAll('.mode-card'));
    var hedef = kartlar[(kartlar.indexOf(kart) + yon + kartlar.length) % kartlar.length];
    sec(hedef.getAttribute('data-mode'));
    hedef.focus();
  });

  // Sunucudan gelen mod değişimi (startup_mode_screen.js) seçimi buradan eşitler.
  window.ModeSelection = { isaretle: isaretle };
})();
