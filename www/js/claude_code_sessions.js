// =============================================================================
// Dosya Yolu: www/js/claude_code_sessions.js
// Açıklama: Bilge Yolaç Oturumları sayfasının istemci köprüsü. Kayıtlı bir
//           oturumun mesaj geçmişini çalışma alanına geri oynatan
//           'cc-hydrate-session' Shiny mesaj işleyicisini sağlar.
//
//           Mesaj görünümü tek kaynaktan üretilir: claude_code.js içindeki
//           addMessage yolu window.MergenClaudeCode.addMessage köprüsüyle
//           yeniden kullanılır. Köprü yoksa (beklenmedik yükleme sırası)
//           içerik textContent ile inert olarak basılır; ham HTML asla
//           güvenilmeyen bir yoldan innerHTML'e verilmez.
// =============================================================================

(function() {
  'use strict';

  // Köprü yokken kullanılan güvenli (inert) yedek mesaj basımı.
  function fallbackAppendMessage(target, msg) {
    var div = document.createElement('div');
    div.className = 'cc-message cc-message-' + (msg.type || 'assistant');

    var body = document.createElement('pre');
    body.className = 'cc-user-pre';
    // Yedek yol inert kalır: HTML yorumlanmaz, metin olarak gösterilir.
    body.textContent = String(msg.content || '').replace(/<[^>]*>/g, ' ');
    div.appendChild(body);

    target.appendChild(div);
  }

  Shiny.addCustomMessageHandler('cc-set-model-selection', function(data) {
    var value = String((data && data.value) || '');
    var inputId = String((data && data.inputId) || '');
    if (!inputId || !value) return;

    var buttons = document.querySelectorAll('.cc-model-tier-btn');
    var selected = null;
    buttons.forEach(function(btn) {
      if (btn.getAttribute('data-value') === value) {
        selected = btn;
      }
    });

    // Geri yüklenen model artık mevcut model listesinde yoksa (yapılandırma
    // kayması) bayat değeri Shiny'e ZORLAMA (Codex P2). Aksi halde bir
    // sonraki çalıştırma, seçicinin artık sunmadığı kullanılamaz bir modeli
    // çalıştırabilir. Bu durumda hâlihazırda etkin/ilk butonun değerine düş.
    var pushValue = value;
    if (selected) {
      var group = selected.closest('.cc-model-tier-group') || document;
      group.querySelectorAll('.cc-model-tier-btn').forEach(function(btn) {
        btn.classList.remove('active');
      });
      selected.classList.add('active');
    } else {
      var fallback = document.querySelector('.cc-model-tier-btn.active') ||
                     (buttons.length ? buttons[0] : null);
      if (!fallback) {
        // Hiç model butonu yok: bayat değeri gönderme, UI'yi olduğu gibi bırak.
        return;
      }
      pushValue = fallback.getAttribute('data-value') || '';
      if (!pushValue) return;
    }

    if (window.Shiny && typeof window.Shiny.setInputValue === 'function') {
      window.Shiny.setInputValue(inputId, pushValue, { priority: 'event' });
    }
  });

  Shiny.addCustomMessageHandler('cc-hydrate-session', function(data) {
    var target = document.getElementById(data.target);
    if (!target) return;

    // Mevcut görünümü temizle; karşılama ekranını gizli tut.
    target.innerHTML = '';

    if (data.welcomeId) {
      var welcome = document.getElementById(data.welcomeId);
      if (welcome) {
        welcome.querySelector('details')?.removeAttribute('open');
        welcome.classList.remove('cc-welcome-active');
      }
    }

    var messages = data.messages || [];
    var bridge = (window.MergenClaudeCode &&
                  typeof window.MergenClaudeCode.addMessage === 'function')
      ? window.MergenClaudeCode.addMessage
      : null;

    for (var i = 0; i < messages.length; i++) {
      var m = messages[i] || {};
      var payload = {
        target: data.target,
        welcomeId: data.welcomeId,
        type: m.type || 'assistant',
        workdir: data.workdirRestore || '',
        hydrated: true,
        content: m.content || '',
        timestamp: m.timestamp || '',
        duration: m.duration || null,
        toolContent: m.toolContent || '',
        senderName: data.senderName || 'Siz',
        characterName: data.characterName || 'Claude Code',
        accentColor: data.accentColor || ''
      };

      if (bridge) {
        bridge(payload);
      } else {
        fallbackAppendMessage(target, payload);
      }
    }

    // Durum çubuğu: oturumun geçmişten yüklendiğini ve resume durumunu göster.
    if (data.statusId) {
      var statusEl = document.getElementById(data.statusId);
      if (statusEl) {
        // Ton sınıfı renkleri iki temada okunur belirteçlerden alır.
        var ton = data.resumeOk ? 'cc-status-ton-success' : 'cc-status-ton-warning';
        var ikon = data.resumeOk ? 'rotate-right' : 'clock-rotate-left';
        var metin = data.resumeOk
          ? 'Oturum yüklendi - devam edilebilir'
          : 'Oturum geçmişi yüklendi';
        statusEl.innerHTML =
          '<i class="fas fa-' + ikon + ' ' + ton + '" aria-hidden="true"></i> ' +
          '<span>' + metin + '</span>';
      }
    }

    if (data.durationId) {
      var durationEl = document.getElementById(data.durationId);
      if (durationEl) durationEl.textContent = '';
    }

    // En alta kaydır (son çalıştırma görünür olsun).
    var wrapper = target.closest('.cc-output-wrapper');
    if (wrapper) {
      wrapper.scrollTop = wrapper.scrollHeight;
    }
  });

  // Oturum satırı "Diğer eylemler" menüsü (yerel <details>): dışarı tıklama
  // veya Escape ile kapanır; aynı anda tek menü açık kalır.
  function satirMenuleriniKapat(haric) {
    document.querySelectorAll('.ccs-row-more[open]').forEach(function(menu) {
      if (menu !== haric) menu.removeAttribute('open');
    });
  }

  document.addEventListener('click', function(e) {
    var menu = e.target && e.target.closest ? e.target.closest('.ccs-row-more') : null;
    if (menu && !e.target.closest('summary') && menu.contains(document.activeElement)) {
      menu.querySelector('summary')?.focus();
    }
    satirMenuleriniKapat(menu && e.target.closest('summary') ? menu : null);
  });

  document.addEventListener('focusin', function(e) {
    satirMenuleriniKapat(e.target.closest('.ccs-row-more'));
  });

  document.addEventListener('keydown', function(e) {
    if (e.key !== 'Escape' || e.defaultPrevented || e.isComposing || document.body.classList.contains('modal-open')) return;
    var acik = document.querySelector('.ccs-row-more[open]');
    if (!acik) return;
    e.preventDefault();
    acik.removeAttribute('open');
    var ozet = acik.querySelector('summary');
    if (ozet) ozet.focus();
  });

})();
