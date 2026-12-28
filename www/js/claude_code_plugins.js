/* =============================================================================
   Dosya Yolu: www/js/claude_code_plugins.js
   Açıklama: Bilge Yolaç komut kutusu panelleri: klasör, model ve eklenti
             çiplerinin açılır panelleri, çip etiketleri ve eklenti sayaç
             rozeti güncellemesi.
   ============================================================================= */

(function() {
  'use strict';

  // --- Eklenti sayaç rozeti güncelleme ---
  Shiny.addCustomMessageHandler('cc-plugins-update-count', function(msg) {
    var badge = document.getElementById(msg.badgeId);
    if (!badge) return;

    if (msg.count > 0) {
      badge.textContent = msg.count;
      badge.classList.remove('cc-hidden');
    } else {
      badge.classList.add('cc-hidden');
    }
  });

  // -------------------------------------------------------------------------
  // BAĞLAM ÇİPLERİ VE AÇILIR PANELLER
  // Klasör, model ve eklenti panelleri komut kutusunun üstünde açılır. Paneller
  // DOM'da kalır (Shiny çıktıları askıya alınmaz); görünürlük sınıfla yönetilir.
  // -------------------------------------------------------------------------
  function paneliKapat(panel, odakGeri) {
    if (!panel || !panel.classList.contains('cc-popover-open')) return;
    panel.classList.remove('cc-popover-open');
    panel.inert = true;
    if (panel.boyutIzleyici) panel.boyutIzleyici.disconnect();
    var cip = document.querySelector('[data-cc-popover="' + panel.id + '"]');
    if (cip) {
      cip.setAttribute('aria-expanded', 'false');
      if (odakGeri) cip.focus();
    }
  }

  function paneliAc(panel, cip) {
    document.querySelectorAll('.cc-popover.cc-popover-open').forEach(function(p) {
      if (p !== panel) paneliKapat(p, false);
    });
    // Panel çipin soluna hizalanır ve komut kutusunun içinde kalır.
    var alan = panel.offsetParent;
    var terminal = panel.closest('.cc-terminal-panel');
    function hizala() {
      var sol = cip.getBoundingClientRect().left - alan.getBoundingClientRect().left;
      var sinir = Math.max(8, alan.clientWidth - panel.offsetWidth - 8);
      panel.style.left = Math.min(Math.max(8, sol), sinir) + 'px';
      if (terminal) {
        var bosluk = alan.getBoundingClientRect().top - terminal.getBoundingClientRect().top - 6;
        panel.style.setProperty('--cc-panel-bosluk', Math.max(0, bosluk) + 'px');
      }
    }
    if (alan) {
      hizala();
      if (typeof ResizeObserver === 'function') {
        panel.boyutIzleyici = new ResizeObserver(hizala);
        panel.boyutIzleyici.observe(alan);
        if (terminal) panel.boyutIzleyici.observe(terminal);
      }
    }
    panel.inert = false;
    panel.tabIndex = -1;
    panel.classList.add('cc-popover-open');
    cip.setAttribute('aria-expanded', 'true');
    var ilk = panel.querySelector('.cc-model-tier-btn.active') || panel.querySelector('input[type="text"], button');
    if (ilk) ilk.focus();
  }

  document.addEventListener('click', function(e) {
    var cip = e.target.closest('[data-cc-popover]');
    if (cip) {
      var panel = document.getElementById(cip.getAttribute('data-cc-popover'));
      if (!panel) return;
      if (panel.classList.contains('cc-popover-open')) paneliKapat(panel, false);
      else paneliAc(panel, cip);
      return;
    }
    // Kademe seçimi paneli kapatır; diğer paneller dış tıklamayla kapanır.
    var kademe = e.target.closest('.cc-model-popover .cc-model-tier-btn');
    if (kademe) {
      paneliKapat(kademe.closest('.cc-popover'), true);
      return;
    }
    document.querySelectorAll('.cc-popover.cc-popover-open').forEach(function(p) {
      if (!p.contains(e.target)) paneliKapat(p, false);
    });
  });

  document.addEventListener('keydown', function(e) {
    if (e.key !== 'Escape' || e.defaultPrevented || e.isComposing) return;
    var acik = document.querySelector('.cc-popover.cc-popover-open');
    var acanCip = acik && e.target.closest && e.target.closest('[data-cc-popover="' + acik.id + '"]');
    if (acik && (acik.contains(e.target) || acanCip)) {
      e.preventDefault();
      paneliKapat(acik, true);
    }
  });

  document.addEventListener('focusin', function(e) {
    var panel = document.querySelector('.cc-popover-open');
    if (panel && !panel.contains(e.target) && !e.target.closest('[data-cc-popover], .modal')) {
      paneliKapat(panel, false);
    }
  });

  // Çip etiketleri: seçili klasörün adı ve etkin model kademesi.
  function cipEtiketleriniGuncelle() {
    document.querySelectorAll('.claude-code-container').forEach(function(kap) {
      var giris = kap.querySelector('.cc-folder-popover input[type="text"]');
      var klasorCip = kap.querySelector('[data-cc-chip="folder"]');
      if (giris && klasorCip) {
        var parcalar = String(giris.value || '').split(/[\\/]+/).filter(Boolean);
        var ad = parcalar.length ? parcalar[parcalar.length - 1] : '';
        klasorCip.querySelector('.cc-chip-label').textContent = ad || 'Proje klasörü seçin';
        klasorCip.classList.toggle('cc-chip-set', !!ad);
        klasorCip.title = ad ? 'Proje klasörü: ' + giris.value : 'Proje klasörü';
      }
      kap.querySelectorAll('.cc-model-tier-btn').forEach(function(dugme) {
        dugme.setAttribute('aria-pressed', String(dugme.classList.contains('active')));
      });
      var aktif = kap.querySelector('.cc-model-tier-btn.active .cc-tier-label');
      var modelEtiket = kap.querySelector('[data-cc-chip="model"] .cc-chip-label');
      if (modelEtiket) modelEtiket.textContent = aktif ? aktif.textContent : 'Model';
    });
  }

  function cipleriBagla() {
    document.querySelectorAll('.cc-popover').forEach(function(p) {
      p.inert = !p.classList.contains('cc-popover-open');
    });
    cipEtiketleriniGuncelle();
    // Sunucu güncellemeleri (updateTextInput) jQuery "change" olayı tetikler.
    if (window.jQuery) {
      window.jQuery(document).on('input change', '.cc-folder-popover input[type="text"]', cipEtiketleriniGuncelle);
    }
    if (typeof MutationObserver === 'function') {
      var gozlemci = new MutationObserver(cipEtiketleriniGuncelle);
      document.querySelectorAll('.cc-model-tier-group').forEach(function(grup) {
        gozlemci.observe(grup, { subtree: true, attributes: true, attributeFilter: ['class'] });
      });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', cipleriBagla);
  } else {
    cipleriBagla();
  }

})();