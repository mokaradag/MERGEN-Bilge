// www/js/layout-manager.js
(function() {
  'use strict';

  let isWidescreenMode = false;
  
  function applyWidescreen(enabled, scopeEl) {
    isWidescreenMode = !!enabled;
  
    const $scope = scopeEl ? $(scopeEl) : $(document);
  
    const $chat = $scope.find('.chat-container').length ? $scope.find('.chat-container') : $('.chat-container');
    const $input = $scope.find('.input-container').length ? $scope.find('.input-container') : $('.input-container');
    const $content = $scope.find('.content-wrapper').length ? $scope.find('.content-wrapper') : $('.content-wrapper');
    const $chatContentWrapper = $scope.find('.chat-content-wrapper').length ? $scope.find('.chat-content-wrapper') : $('.chat-content-wrapper');
  
    if (enabled) {
      $chat.addClass('widescreen-mode');
      $input.addClass('widescreen-mode');
      $content.addClass('widescreen-mode');
      $chatContentWrapper.addClass('widescreen').removeClass('normal-screen');
    } else {
      $chat.removeClass('widescreen-mode');
      $input.removeClass('widescreen-mode');
      $content.removeClass('widescreen-mode');
      $chatContentWrapper.removeClass('widescreen').addClass('normal-screen');
    }
  
    updateMessageWrappersForWidescreen($scope);
  }
  
	function updateMessageWrappersForWidescreen(scopeEl) {
	  // Artık gerekli değil, CSS .chat-container sınıfına göre çalışıyor
	}

  // Export
  window.applyWidescreen = applyWidescreen;
  window.updateMessageWrappersForWidescreen = updateMessageWrappersForWidescreen;
  window.isWidescreenMode = function() { return isWidescreenMode; };
})();

// Üst çubuk sayfa başlığı: etkin kenar çubuğu sekmesinden türetilir.
// Yalnız textContent kullanılır; menü metni HTML olarak yorumlanmaz.
(function () {
  'use strict';

  var DEFAULT_EYEBROW = 'MERGEN Bilge';

  // Menü bağlantısının görünür etiketini sade metin olarak döndürür.
  function linkLabel(link) {
    if (!link) return '';
    var span = link.querySelector(':scope > span');
    var text = span ? span.textContent : link.textContent;
    return (text || '').replace(/\s+/g, ' ').trim();
  }

  // Başlığı ve üst grup adını yazar; alt menü değilse ürün adı gösterilir.
  function renderTopbarTitle(link) {
    var titleEl = document.getElementById('mb_topbar_title');
    var eyebrowEl = document.getElementById('mb_topbar_eyebrow');
    var title = linkLabel(link);
    if (!titleEl || !title) return;
    var group = link.closest('.treeview-menu');
    var parentLink = group && group.parentElement ? group.parentElement.querySelector(':scope > a') : null;
    titleEl.textContent = title;
    if (eyebrowEl) eyebrowEl.textContent = parentLink ? linkLabel(parentLink) : DEFAULT_EYEBROW;
  }

  function renderActiveTopbarTitle() {
    var link = document.querySelector('.sidebar-menu li.active > a[data-value]') ||
      document.querySelector('.sidebar-menu a[data-value]');
    if (link) renderTopbarTitle(link);
  }

  if (window.jQuery) {
    window.jQuery(document).on('shown.bs.tab', '.sidebar-menu a[data-toggle="tab"]', function () {
      renderTopbarTitle(this);
    });
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', renderActiveTopbarTitle);
  } else {
    renderActiveTopbarTitle();
  }
})();
