// www/js/settings_model_info.js
// Dosya Yolu: www/js/settings_model_info.js
// Açıklama: Ayarlar > Genel > Varsayılan model satırının açıklamasını (model
//           tanımı, bağlam boyutu, düşünme yeteneği) seçili modele göre
//           günceller. Ayrıca ayar satırlarının görünür açıklamalarını
//           denetimlere aria-describedby ile bağlar.

(function () {
  'use strict';

  var NS_PREFIX = 'settings_yapilandirma_module-';
  var _aciklamaSayaci = 0;

  // aria-describedby kimliklerini mevcut ilişkiyi bozmadan birleştirir.
  function appendDescribedById(element, descriptionId) {
    var current = (element.getAttribute('aria-describedby') || '')
      .split(/\s+/)
      .filter(Boolean);
    if (current.indexOf(descriptionId) === -1) current.push(descriptionId);
    element.setAttribute('aria-describedby', current.join(' '));
  }

  // Ayar satırı açıklamasını satırdaki denetimlerin erişilebilir açıklaması yapar.
  function syncRowDescriptions(root) {
    (root || document).querySelectorAll('.mb-ayar-satir').forEach(function (satir) {
      var aciklama = satir.querySelector('.mb-ayar-satir-aciklama');
      if (!aciklama) return;
      if (!aciklama.id) {
        _aciklamaSayaci += 1;
        aciklama.id = 'mb-ayar-aciklama-' + _aciklamaSayaci;
      }
      satir.querySelectorAll(
        '.mb-ayar-satir-kontrol input:not([type="hidden"]), .mb-ayar-satir-kontrol select, ' +
        '.mb-ayar-satir-kontrol button, .mb-ayar-satir-kontrol a[href]'
      ).forEach(function (denetim) {
        appendDescribedById(denetim, aciklama.id);
      });
    });
  }

  function getModelMeta() {
    var panel = document.getElementById(NS_PREFIX + 'model_info_panel');
    if (!panel) return null;
    try {
      return JSON.parse(panel.getAttribute('data-model-meta') || 'null');
    } catch (e) {
      return null;
    }
  }

  // Model açıklamasını ve rozetleri günceller (metin textContent ile yazılır).
  function updateModelInfoPanel(meta) {
    var panel = document.getElementById(NS_PREFIX + 'model_info_panel');
    if (!panel || !meta) return;
    var descEl = panel.querySelector('.model-info-description');
    var contextEl = panel.querySelector('.context-value');
    var thinkingBadge = panel.querySelector('.thinking-badge');

    if (descEl) descEl.textContent = meta.description || '';
    if (contextEl) contextEl.textContent = meta.context_size ? meta.context_size + ' bağlam' : '-';
    if (thinkingBadge) {
      var aciklama = meta.thinking ? 'Düşünme destekleniyor' : 'Düşünme desteklenmiyor';
      thinkingBadge.textContent = aciklama;
      thinkingBadge.title = aciklama;
      thinkingBadge.classList.toggle('sr-only', !meta.thinking);
      thinkingBadge.classList.toggle('thinking-active', !!meta.thinking);
      thinkingBadge.classList.toggle('thinking-inactive', !meta.thinking);
    }
  }

  // Seçeneklere model simgesini (yoksa) ekler; updateSelectInput sonrası da çağrılır.
  function addDropdownIcons(select, allMeta) {
    select.querySelectorAll('option').forEach(function (opt) {
      var meta = allMeta[opt.value];
      if (!meta || !meta.icon) return;
      if (opt.textContent.indexOf(meta.icon) !== -1) return;
      opt.textContent = meta.icon + ' ' + opt.textContent;
    });
  }

  function refresh() {
    var selectEl = document.getElementById(NS_PREFIX + 'model_selection');
    var allMeta = getModelMeta();
    if (!selectEl || !allMeta) return;
    addDropdownIcons(selectEl, allMeta);
    updateModelInfoPanel(allMeta[selectEl.value]);
  }

  function initModelInfo() {
    var panel = document.getElementById(NS_PREFIX + 'model_info_panel');
    if (!panel || panel.dataset.initialized) return;
    panel.dataset.initialized = 'true';
    syncRowDescriptions(document);
    refresh();
  }

  if (window.jQuery) {
    var $doc = window.jQuery(document);
    $doc.on('change', '#' + NS_PREFIX + 'model_selection', refresh);
    // Ana Söyleşi'den model değişince updateSelectInput seçenekleri yeniler.
    $doc.on('shiny:updateinput', function (event) {
      if (event.target && event.target.id === NS_PREFIX + 'model_selection') {
        window.setTimeout(refresh, 0);
      }
    });
    $doc.on('shiny:connected', initModelInfo);
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initModelInfo);
  } else {
    initModelInfo();
  }
})();
