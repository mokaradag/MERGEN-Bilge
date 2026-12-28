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

  var DEFAULT_SUBTITLE = 'MERGEN Bilge';
  // Üst düzey sayfaların kısa açıklaması; alt sayfalarda grup adı kullanılır.
  var PAGE_SUBTITLES = {
    chat: 'Kurumsal yapay zekâ ile söyleşi ve analiz',
    ortak_calismalar: 'Ekip ile paylaşılan söyleşi ve oturumlar',
    files: 'Yüklenen belgeler ve üretilen çıktılar',
    health: 'Sistem sağlığı ve izleme'
  };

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
    var subtitleEl = document.getElementById('mb_topbar_subtitle');
    var title = linkLabel(link);
    if (!titleEl || !title) return;
    var group = link.closest('.treeview-menu');
    var parentLink = group && group.parentElement ? group.parentElement.querySelector(':scope > a') : null;
    titleEl.textContent = title;
    if (!subtitleEl) return;
    subtitleEl.textContent = parentLink ? linkLabel(parentLink) :
      (PAGE_SUBTITLES[link.getAttribute('data-value')] || DEFAULT_SUBTITLE);
  }

  function renderActiveTopbarTitle() {
    var link = document.querySelector('.sidebar-menu li.active > a[data-value]') ||
      document.querySelector('.sidebar-menu a[data-value]');
    if (link) renderTopbarTitle(link);
  }

  // Kenar çubuğundaki gizli araç grubunu (Ayarlar, Destek, Yönetim) bulur.
  // Anahtar sınıfta taşınır: renderMenu öğe niteliklerini değil sınıfı korur.
  function toolGroup(key) {
    var groups = document.querySelectorAll('.sidebar-menu li.mb-nav-tool');
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].classList.contains('mb-nav-tool-' + key)) return groups[i];
    }
    return null;
  }

  function toolKeyOf(group) {
    var classes = group ? group.classList : [];
    for (var i = 0; i < classes.length; i++) {
      if (classes[i].indexOf('mb-nav-tool-') === 0) return classes[i].slice(12);
    }
    return '';
  }

  function sidebarLinkFor(tabName) {
    var links = document.querySelectorAll('.sidebar-menu a[data-value]');
    for (var i = 0; i < links.length; i++) {
      if (links[i].getAttribute('data-value') === tabName) return links[i];
    }
    return null;
  }

  // Etkin sayfanın ait olduğu üst çubuk aracını ve menü öğesini işaretler.
  function syncActiveTool(link) {
    var active = link || document.querySelector('.sidebar-menu li.active > a[data-value]');
    var key = toolKeyOf(active ? active.closest('li.mb-nav-tool') : null);
    var target = active ? active.getAttribute('data-value') : '';
    document.querySelectorAll('.mb-topbar-tool[data-mb-tool]').forEach(function (tool) {
      tool.classList.toggle('is-current', tool.getAttribute('data-mb-tool') === key);
    });
    document.querySelectorAll('.mb-topbar-tool-menu a[data-mb-target]').forEach(function (item) {
      if (item.getAttribute('data-mb-target') === target) {
        item.setAttribute('aria-current', 'page');
      } else {
        item.removeAttribute('aria-current');
      }
    });
  }

  // Üst çubuk araç menülerini gizli kenar çubuğu gruplarından üretir.
  // Öğeler createElement + textContent ile kurulur; HTML yorumlanmaz.
  function buildToolMenus() {
    document.querySelectorAll('.mb-topbar-tool[data-mb-tool]').forEach(function (tool) {
      var menu = tool.querySelector('.mb-topbar-tool-menu');
      if (!menu) return;
      var group = toolGroup(tool.getAttribute('data-mb-tool'));
      var links = group ? group.querySelectorAll('.treeview-menu a[data-value]') : [];
      var imza = Array.prototype.map.call(links, function (l) {
        var ic = l.querySelector('i');
        return (l.getAttribute('data-value') || '') + '|' + linkLabel(l) + '|' + (ic ? ic.className : '');
      }).join('\n');
      tool.hidden = links.length === 0;
      if (menu.dataset.mbImza === imza) return;
      var odakli = menu.contains(document.activeElement) ? document.activeElement : null;
      var odakHedef = odakli ? odakli.getAttribute('data-mb-target') : null;
      menu.dataset.mbImza = imza;
      while (menu.firstChild) menu.removeChild(menu.firstChild);
      Array.prototype.forEach.call(links, function (link) {
        var li = document.createElement('li');
        li.setAttribute('role', 'none');
        var item = document.createElement('a');
        item.href = '#';
        item.setAttribute('role', 'menuitem');
        item.setAttribute('data-mb-target', link.getAttribute('data-value'));
        var srcIcon = link.querySelector('i');
        if (srcIcon) {
          var icon = document.createElement('i');
          icon.className = srcIcon.className;
          icon.setAttribute('aria-hidden', 'true');
          item.appendChild(icon);
        }
        var label = document.createElement('span');
        label.textContent = linkLabel(link);
        item.appendChild(label);
        li.appendChild(item);
        menu.appendChild(li);
      });
      if (odakli) {
        var yeni = odakHedef && menu.querySelector('a[data-mb-target="' + CSS.escape(odakHedef) + '"]');
        var dugme = tool.querySelector('.mb-topbar-tool-btn');
        if (yeni && !tool.hidden) yeni.focus();
        else if (dugme && !tool.hidden) dugme.focus();
      }
    });
    syncActiveTool();
  }

  // Menü öğesi gizli kenar çubuğu bağlantısını tetikler: sekme yönlendirmesi
  // ve sunucu tarafı yetki denetimi olduğu gibi kalır.
  document.addEventListener('click', function (event) {
    var item = event.target.closest ? event.target.closest('.mb-topbar-tool-menu a[data-mb-target]') : null;
    if (!item) return;
    event.preventDefault();
    var link = sidebarLinkFor(item.getAttribute('data-mb-target'));
    if (link) {
      link.click();
      item.closest('.mb-topbar-tool').querySelector('.mb-topbar-tool-btn').focus();
    }
  });

  if (window.jQuery) {
    window.jQuery(document).on('shown.bs.tab', '.sidebar-menu a[data-toggle="tab"]', function () {
      renderTopbarTitle(this);
      syncActiveTool(this);
    });
    // Yönetici grubu sunucudan yetkiye göre gelir; menü her çizimde yenilenir.
    window.jQuery(document).on('shiny:value', function (event) {
      if (event.name === 'admin_menu_item') window.setTimeout(buildToolMenus, 0);
    });
  }

  function initTopbar() {
    renderActiveTopbarTitle();
    buildToolMenus();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initTopbar);
  } else {
    initTopbar();
  }
})();

// Daraltılabilir kenar çubuğu (MERGEN Rota rayı): sabitli geniş görünüm ile
// daraltılmış ray arasında geçiş. Rayda menü, üzerine gelince ya da klavye
// odağıyla geçici olarak genişler; içerik yerinden oynamaz. Tercih yalnız bu
// tarayıcıda saklanır. Dar ekranda AdminLTE kaydırmalı menüsü geçerlidir.
(function () {
  'use strict';

  var STORAGE_KEY = 'mergen_bilge_sidebar_v1';
  var root = document.documentElement;
  var leaveTimer = null;

  function readPinned() {
    try { return window.localStorage.getItem(STORAGE_KEY) !== 'rail'; } catch (e) { return true; }
  }

  function writePinned(pinned) {
    try { window.localStorage.setItem(STORAGE_KEY, pinned ? 'pinned' : 'rail'); } catch (e) { /* özel kip */ }
  }

  function applyPinned(pinned) {
    root.classList.toggle('mb-sidebar-rail', !pinned);
    if (pinned) root.classList.remove('mb-sidebar-peek');
    var label = pinned ? 'Kenar çubuğunu daralt' : 'Kenar çubuğunu sabitle';
    document.querySelectorAll('.mb-sidebar-pin-btn').forEach(function (btn) {
      btn.classList.toggle('active', pinned);
      btn.setAttribute('aria-pressed', pinned ? 'true' : 'false');
      btn.setAttribute('aria-label', label);
      btn.setAttribute('title', label);
    });
  }

  function setPeek(open) {
    window.clearTimeout(leaveTimer);
    if (!root.classList.contains('mb-sidebar-rail')) return;
    root.classList.toggle('mb-sidebar-peek', !!open);
  }

  // Genişlik değişiminden sonra grafik ve tabloların yeniden ölçülmesi için.
  function notifyResize() {
    window.setTimeout(function () { window.dispatchEvent(new Event('resize')); }, 340);
  }

  function inShellEdge(node) {
    return !!(node && node.closest && node.closest('.main-sidebar, .main-header .logo'));
  }

  function gorunurMenuBaglantisi(menu) {
    if (!menu) return null;
    var adaylar = [
      menu.querySelector(':scope > li.active > a[data-value]'),
      menu.querySelector('li.active > a[data-value]')
    ].concat(Array.prototype.slice.call(menu.querySelectorAll(':scope > li > a[data-value], a[data-value]')));
    for (var i = 0; i < adaylar.length; i++) {
      var a = adaylar[i];
      if (!a || a.closest('.treeview-menu')) continue;
      if (a.getClientRects && a.getClientRects().length > 0) return a;
    }
    return null;
  }

  document.addEventListener('click', function (event) {
    var btn = event.target.closest ? event.target.closest('.mb-sidebar-pin-btn') : null;
    if (!btn) return;
    var pinned = root.classList.contains('mb-sidebar-rail');
    var klavye = !pinned && event.detail === 0 && document.activeElement === btn;
    if (klavye) {
      var hedef = gorunurMenuBaglantisi(document.querySelector('.main-sidebar .sidebar-menu'));
      if (hedef) hedef.focus();
    }
    writePinned(pinned);
    applyPinned(pinned);
    if (!pinned) {
      if (document.activeElement === btn) btn.blur();
      setPeek(inShellEdge(document.activeElement));
    }
    notifyResize();
  });

  document.addEventListener('mouseover', function (event) {
    if (inShellEdge(event.target) && !inShellEdge(event.relatedTarget)) setPeek(true);
  });

  document.addEventListener('mouseout', function (event) {
    if (!inShellEdge(event.target) || inShellEdge(event.relatedTarget)) return;
    window.clearTimeout(leaveTimer);
    leaveTimer = window.setTimeout(function () {
      var odak = document.activeElement;
      setPeek(inShellEdge(odak) && odak.matches(':focus-visible'));
    }, 120);
  });

  document.addEventListener('focusin', function (event) {
    if (inShellEdge(event.target)) setPeek(true);
  });

  // Başlık gibi odak almayan bir yüzeye tıklanınca yeni bir focusin gelmez.
  document.addEventListener('focusout', function (event) {
    if (inShellEdge(event.target) && !inShellEdge(event.relatedTarget) &&
        !document.querySelector('.main-sidebar:hover, .main-header .logo:hover')) setPeek(false);
  });

  document.addEventListener('keydown', function (event) {
    if (!event.defaultPrevented && !event.isComposing && event.key === 'Escape' &&
        root.classList.contains('mb-sidebar-peek') && !document.querySelector('.modal.in, .chat-search-overlay.active, #shortcuts_modal, .feedback-modal-overlay:not(.hidden)')) {
      event.preventDefault();
      if (inShellEdge(document.activeElement)) {
        document.querySelector('.main-sidebar .mb-sidebar-pin-btn')?.focus({ preventScroll: true });
      }
      setPeek(false);
    }
  });

  applyPinned(readPinned());
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { applyPinned(readPinned()); });
  }
})();
