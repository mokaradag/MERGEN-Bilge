// =============================================================================
// Dosya Yolu: www/js/claude_code.js
// Açıklama: Claude Code entegrasyon sayfasının istemci tarafı mantığı.
//           Mesaj gösterimi, araç kullanımı görüntüleme, düşünme durumu
//           göstergesi ve mesaj döngüsü, klavye kısayolları ve prompt
//           değeri yönetimini sağlar.
// =============================================================================

(function() {
  'use strict';

  // -------------------------------------------------------------------------
  // DURUM ÇUBUĞU: sunucunun renk ipucu anlamsal tona çevrilir; renk iki
  // temada da okunur kalsın diye CSS belirteçlerinden gelir. Metin DOM
  // düğümüyle yazılır (innerHTML yok).
  // -------------------------------------------------------------------------
  // Sınıf adları tam yazılır: kaynakta aranabilir kalır, öneki birleştirilmez.
  var DURUM_TONLARI = {
    '#64b5f6': 'cc-status-ton-info', '#81c784': 'cc-status-ton-success',
    '#ffb74d': 'cc-status-ton-warning', '#e57373': 'cc-status-ton-danger'
  };

  function durumuYaz(el, ikonSinifi, metin, renk) {
    if (!el) return;
    var tonSinifi = DURUM_TONLARI[String(renk || '').toLowerCase()] || '';
    var ikon = document.createElement('i');
    ikon.className = 'fas fa-' + ikonSinifi + (tonSinifi ? ' ' + tonSinifi : '');
    ikon.setAttribute('aria-hidden', 'true');
    var yazi = document.createElement('span');
    yazi.textContent = metin || '';
    el.textContent = '';
    el.appendChild(ikon);
    el.appendChild(yazi);
  }

  // Yanıt avatarı: güvenilir, sabit marka işareti tanımı (kullanıcı verisi yok).
  var MARKA_AVATARI = '<span class="cc-avatar cc-avatar-ai" aria-hidden="true">' +
    '<svg viewBox="0 0 32 32" focusable="false">' +
    '<circle class="mb-bm-ring" cx="16" cy="16" r="13.5"></circle>' +
    '<path class="mb-bm-star" d="M16 7.5c.9 4.6 3.4 7.1 8 8-4.6.9-7.1 3.4-8 8-.9-4.6-3.4-7.1-8-8 4.6-.9 7.1-3.4 8-8Z"></path>' +
    '<circle class="mb-bm-dot" cx="23.2" cy="8.8" r="2.2"></circle></svg></span>';

  // Mesaj eylemleri Ana Söyleşi ile aynı düğme dilindedir; işaretleme sabittir.
  var MESAJ_EYLEMLERI = {
    user: [['duzenle', 'far fa-pen-to-square', 'Düzenle'], ['kopyala', 'far fa-copy', 'Kopyala']],
    assistant: [['kopyala', 'far fa-copy', 'Kopyala'], ['yeniden', 'fas fa-arrows-rotate', 'Yeniden çalıştır']]
  };

  function eylemCubugu(tur) {
    var liste = MESAJ_EYLEMLERI[tur] || [];
    var html = '';
    for (var i = 0; i < liste.length; i++) {
      html += '<button type="button" class="btn btn-default message-action-btn cc-msg-action" data-cc-eylem="' +
        liste[i][0] + '" title="' + liste[i][2] + '" aria-label="' + liste[i][2] + '">' +
        '<i class="' + liste[i][1] + '" aria-hidden="true"></i></button>';
    }
    return html ? '<div class="cc-message-actions">' + html + '</div>' : '';
  }

  // Kullanıcı avatarı kenar çubuğundaki fotoğraftan ya da baş harflerden üretilir.
  function kullaniciAvatari() {
    var el = document.createElement('span');
    el.className = 'cc-avatar cc-avatar-user';
    el.setAttribute('aria-hidden', 'true');
    var foto = document.querySelector('.mb-sidebar-user-avatar img');
    if (foto && foto.style.display !== 'none' && foto.naturalWidth > 0) {
      var img = document.createElement('img');
      img.src = foto.src;
      img.alt = '';
      el.appendChild(img);
    } else {
      var basHarf = document.querySelector('.mb-sidebar-user-avatar-fallback');
      el.textContent = basHarf ? basHarf.textContent.trim() : '';
    }
    return el;
  }

  // -------------------------------------------------------------------------
  // ARAÇ KULLANIMI GÖRÜNTÜLEMESİ (açılır/kapanır)
  // -------------------------------------------------------------------------
  function toggleToolBlock(el) {
    var result = el.closest('.cc-tool-block').querySelector('.cc-tool-result');
    if (result) {
      var gizli = result.classList.toggle('cc-tool-result-hidden');
      el.setAttribute('aria-expanded', String(!gizli));
      var icon = el.querySelector('.cc-tool-toggle-icon');
      if (icon) { icon.classList.toggle('fa-chevron-down'); icon.classList.toggle('fa-chevron-right'); }
      var section = el.closest('.cc-tool-section');
      var tumu = section && section.querySelector('.cc-tool-toggle-all');
      if (tumu) {
        var hepsiGizli = Array.from(section.querySelectorAll('.cc-tool-result')).every(function(r) { return r.classList.contains('cc-tool-result-hidden'); });
        var etiket = hepsiGizli ? 'Tüm araç sonuçlarını göster' : 'Tüm araç sonuçlarını gizle';
        tumu.setAttribute('aria-expanded', String(!hepsiGizli));
        tumu.setAttribute('aria-label', etiket);
        tumu.setAttribute('title', etiket);
        var ti = tumu.querySelector('i');
        if (ti) { ti.classList.remove('fa-eye', 'fa-eye-slash'); ti.classList.add(hepsiGizli ? 'fa-eye-slash' : 'fa-eye'); }
      }
    }
  }

  // Tüm araç sonuçlarını gizle/göster
  window.ccToggleAllTools = function(el) {
    var section = el.closest('.cc-tool-section');
    if (!section) return;
    var results = section.querySelectorAll('.cc-tool-result');
    var icon = el.querySelector('i');
    var allHidden = Array.from(results).every(function(r) { return r.classList.contains('cc-tool-result-hidden'); });
    results.forEach(function(r) { r.classList.toggle('cc-tool-result-hidden', !allHidden); });
    section.querySelectorAll('.cc-tool-header[role="button"]').forEach(function(baslik) {
      baslik.setAttribute('aria-expanded', String(allHidden));
    });
    section.querySelectorAll('.cc-tool-toggle-icon').forEach(function(h) {
      h.classList.remove('fa-chevron-right', 'fa-chevron-down');
      h.classList.add(allHidden ? 'fa-chevron-down' : 'fa-chevron-right');
    });
    var etiket = allHidden ? 'Tüm araç sonuçlarını gizle' : 'Tüm araç sonuçlarını göster';
    el.setAttribute('aria-expanded', String(allHidden));
    el.setAttribute('aria-label', etiket);
    el.setAttribute('title', etiket);
    if (icon) { icon.classList.remove('fa-eye', 'fa-eye-slash'); icon.classList.add(allHidden ? 'fa-eye' : 'fa-eye-slash'); }
  };

  // Araç blokları için tıklama işleyicisi (event delegation)
  document.addEventListener('click', function(e) {
    var header = e.target.closest('.cc-tool-header');
    if (header && header.getAttribute('role') === 'button' && header.closest('.cc-tool-block')) {
      toggleToolBlock(header);
    }
  });

  // -------------------------------------------------------------------------
  // MESAJ EKLEME
  // -------------------------------------------------------------------------
  function addMessage(data) {
    var target = document.getElementById(data.target);
    if (!target) return;

    // Karşılama ekranını gizle ve animasyonu durdur
    if (data.welcomeId) {
      var welcome = document.getElementById(data.welcomeId);
      if (welcome?.classList.contains('cc-welcome-active')) {
        welcome.querySelector('details')?.removeAttribute('open');
        welcome.classList.remove('cc-welcome-active');
      }
    }

    var msgDiv = document.createElement('div');
    var typeClass = 'cc-message-' + (data.type || 'assistant');
    msgDiv.className = 'cc-message ' + typeClass;
    if (data.type === 'user') {
      msgDiv.dataset.ccWorkdir = data.workdir || '';
      if (data.hydrated && !data.workdir) msgDiv.dataset.ccProjeEksik = 'true';
    }

    // Başlık
    var headerHtml = '<div class="cc-message-header">';
    if (data.type === 'user') {
      headerHtml += '<span class="cc-message-sender">' + (data.senderName || 'Siz') + '</span>';
    } else if (data.type === 'error') {
      headerHtml += '<span class="cc-message-sender">Hata</span>';
    } else {
      headerHtml += '<span class="cc-message-sender">' + (data.characterName || 'Claude Code') + '</span>';
    }

    if (data.timestamp) headerHtml += '<span class="cc-message-time">' + data.timestamp + '</span>';
    if (data.duration) headerHtml += '<span class="cc-message-duration">' + String(data.duration).replace('.', ',') + ' sn</span>';
    headerHtml += '</div>';

    // Araç kullanımı (açılır/kapanır bloklar, tümünü gizle/göster düğmesi)
    var toolHtml = '';
    if (data.toolContent && data.toolContent.indexOf('<div class="cc-tool-section">') === 0) {
      toolHtml = data.toolContent;
    } else if (data.toolContent && data.toolContent.length > 0) {
      toolHtml = '<div class="cc-tool-section">' +
                 '<div class="cc-tool-section-header">' +
                 '<i class="fas fa-cogs"></i> Araç Kullanımları' +
                 '<span class="cc-tool-toggle-all" role="button" tabindex="0" aria-expanded="true" onclick="window.ccToggleAllTools(this)" aria-label="Tüm araç sonuçlarını gizle" title="Tüm araç sonuçlarını gizle">' +
                 '<i class="fas fa-eye"></i></span>' +
                 '</div>' + data.toolContent + '</div>';
    }

    // İçerik (mojibake düzeltmesi: R/Shiny çift kodlama sorunu)
    var content = data.content || '';
    if (data.type !== 'user') {
      content = content.replace(/>([^<]+)</g, function(match, txt) {
        var fixed = txt;
        if (typeof window.ccFixMojibake === 'function') fixed = window.ccFixMojibake(fixed);
        if (typeof window.ccFixMojibakeText === 'function') fixed = window.ccFixMojibakeText(fixed);
        return '>' + fixed + '<';
      });
    }
    var bodyHtml = '<div class="cc-message-body">' + (data.type === 'user' ? '<pre class="cc-user-pre">' + data.content + '</pre>' : content) + '</div>';

    msgDiv.innerHTML = headerHtml + toolHtml + bodyHtml;
    if (window.MergenClaudeCode && typeof window.MergenClaudeCode.kabukEsitle === 'function' && msgDiv.querySelector('.cc-tool-section')) {
      window.MergenClaudeCode.kabukEsitle(msgDiv);
    }

    var baslikEl = msgDiv.querySelector('.cc-message-header');
    if (data.type === 'user') {
      msgDiv.appendChild(kullaniciAvatari());
    } else if (data.type !== 'error' && baslikEl) {
      baslikEl.insertAdjacentHTML('afterbegin', MARKA_AVATARI);
    }
    if (data.type !== 'error' && baslikEl) {
      baslikEl.insertAdjacentHTML('beforeend', eylemCubugu(data.type === 'user' ? 'user' : 'assistant'));
    }

    if (data.type !== 'user' && !window.extractMessageTextFromNode(msgDiv.querySelector('.cc-message-body')).trim()) {
      var kopyala = msgDiv.querySelector('[data-cc-eylem="kopyala"]');
      if (kopyala) kopyala.remove();
    }
    var wrapper = target.closest('.cc-output-wrapper');
    var dipte = !wrapper || (wrapper.scrollHeight - wrapper.scrollTop - wrapper.clientHeight <= 64);
    target.appendChild(msgDiv);

    // Otomatik kaydır: kullanıcı dipteyse odak içeride olsa da akışı izle
    if (wrapper && (dipte || !target.contains(document.activeElement))) {
      wrapper.scrollTop = wrapper.scrollHeight;
    }
  }

  // Oturum hidrasyonu (claude_code_sessions.js) mevcut mesaj render yolunu
  // yeniden kullanabilsin diye dar bir ad-alanlı köprü aç. Üretimde başka
  // tüketicisi yoktur; mesaj görünümü tek kaynaktan (addMessage) üretilir.
  window.MergenClaudeCode = window.MergenClaudeCode || {};
  window.MergenClaudeCode.addMessage = addMessage;
  window.MergenClaudeCode.markaAvatari = MARKA_AVATARI;
  window.MergenClaudeCode.eylemCubugu = eylemCubugu;

  // Mesaj eylemleri: kopyala, komutu düzenlemek için kutuya al, önceki
  // komutu mevcut Çalıştır düğmesiyle yeniden çalıştır (yeni sunucu yolu yok).
  document.addEventListener('click', function(e) {
    var btn = e.target.closest('.cc-msg-action');
    var mesaj = btn && btn.closest('.cc-message');
    var kap = mesaj && mesaj.closest('.claude-code-container');
    if (!kap) return;
    var kutu = kap.querySelector('.cc-prompt-input');
    var govde = mesaj.querySelector('.cc-message-body');
    var eylem = btn.getAttribute('data-cc-eylem');
    if (eylem === 'kopyala' && govde && window.copyMessageContent) {
      var metin = window.extractMessageTextFromNode(govde);
      if (metin) window.copyMessageContent(btn, metin);
      return;
    }
    if (!kutu || (eylem !== 'duzenle' && eylem !== 'yeniden')) return;

    var calistir = kap.querySelector('.cc-run-btn');
    var kaynak = mesaj;
    if (eylem === 'yeniden') {
      if (!calistir || calistir.disabled) return;
      kaynak = mesaj.previousElementSibling;
      while (kaynak && !kaynak.classList.contains('cc-message-user')) kaynak = kaynak.previousElementSibling;
    }
    var komut = kaynak && kaynak.querySelector('.cc-message-body');
    var deger = komut && (komut.textContent || '').trim();
    if (!deger) return;
    if (eylem === 'yeniden') {
      var dizin = kap.querySelector('.cc-folder-popover input[type="text"]');
      if (kaynak.dataset.ccProjeEksik || !dizin || dizin.value !== kaynak.dataset.ccWorkdir) {
        window.showToast('Önce komutun kaydedildiği proje klasörünü geri yükleyin.', 'warning');
        return;
      }
      if (deger.indexOf('[[MERGEN-REDACTED]]') !== -1) {
        window.showToast('Maskeli komut doğrudan çalıştırılamaz. Düzenle ile gözden geçirin.', 'warning');
        return;
      }
    }
    if (kutu.value && kutu.value !== deger &&
        !window.confirm('Gönderilmemiş taslak bu komutla değiştirilsin mi?')) return;
    kutu.value = deger;
    kutu.dispatchEvent(new Event('input', { bubbles: true }));
    kutu.focus();
    if (eylem === 'yeniden') calistir.click();
  });

  // -------------------------------------------------------------------------
  // PROMPT DEĞER OKUMA YARDIMCISI
  // Shiny'nin raw textarea'dan değer okuması için prompt değerini gönderir
  // -------------------------------------------------------------------------
  function sendPromptValue(ns) {
    var textarea = document.querySelector('.cc-prompt-input');
    if (!textarea) return;
    var value = textarea.value || '';
    // Shiny'ye prompt değerini gönder
    var inputId = ns ? ns.replace(/-$/, '') + '-prompt_value' : 'claude_code_module-prompt_value';
    Shiny.setInputValue(inputId, value, {priority: 'event'});
  }

  // -------------------------------------------------------------------------
  // SHINY MESAJ İŞLEYİCİLERİ
  // -------------------------------------------------------------------------

  // Mesaj Ekleme
  Shiny.addCustomMessageHandler('cc-add-message', function(data) {
    addMessage(data);
  });

  // Çıktıyı Temizle ve karşılama ekranını göster
  Shiny.addCustomMessageHandler('cc-clear-output', function(data) {
    var target = document.getElementById(data.target);
    if (target) target.innerHTML = '';

    var statusEl = document.getElementById(data.statusId);
    if (statusEl) statusEl.innerHTML = '';

    var durationEl = document.getElementById(data.durationId);
    if (durationEl) durationEl.textContent = '';

    if (data.welcomeId) {
      var welcome = document.getElementById(data.welcomeId);
      if (welcome) {
        welcome.classList.add('cc-welcome-active');
        welcome.querySelector('details')?.setAttribute('open', '');
      }
    }
  });

  // Düşünme göstergesini başlat
  Shiny.addCustomMessageHandler('cc-thinking-start', function(data) {
    var overlay = document.getElementById(data.overlayId);
    var textEl = document.getElementById(data.textId);
    var statusEl = document.getElementById(data.statusId);
    var durationEl = document.getElementById(data.durationId);

    if (overlay) overlay.classList.remove('cc-hidden');

    if (textEl) {
      textEl.textContent = data.message || 'Düşünüyor...';
    }

    durumuYaz(statusEl, 'spinner fa-spin', 'Çalışıyor...', '#64B5F6');

    // Canlı süre sayacını başlat
    if (window.ccDurationInterval) {
      clearInterval(window.ccDurationInterval);
      window.ccDurationInterval = null;
    }

    window.ccDurationStart = Date.now();

    if (durationEl) {
      durationEl.textContent = '0 sn';
    }

    window.ccDurationInterval = setInterval(function() {
      var currentDurationEl = document.getElementById(data.durationId);
      if (!currentDurationEl) return;

      var elapsedSec = Math.floor((Date.now() - window.ccDurationStart) / 1000);
      currentDurationEl.textContent = elapsedSec + ' sn';
    }, 1000);

    // Düşünme mesajını periyodik değiştir (3 saniyede bir)
    // Sunucu tarafına istek göndererek yeni mesaj al
    if (window.ccThinkingInterval) clearInterval(window.ccThinkingInterval);
    window.ccThinkingInterval = setInterval(function() {
      // Overlay hala görünür mü kontrol et (DOM'dan tekrar al)
      var currentOverlay = document.getElementById(data.overlayId);
      var currentTextEl = document.getElementById(data.textId);
      if (currentTextEl && currentOverlay && !currentOverlay.classList.contains('cc-hidden')) {
        var tickId = data.statusId.replace('status_text', 'thinking_tick');
        Shiny.setInputValue(tickId, Math.random(), {priority: 'event'});
      } else {
        // Overlay gizlenmişse interval'i temizle
        clearInterval(window.ccThinkingInterval);
        window.ccThinkingInterval = null;
      }
    }, 3000);
  });

  // Düşünme göstergesini durdur
  Shiny.addCustomMessageHandler('cc-thinking-stop', function(data) {
    var overlay = document.getElementById(data.overlayId);
    if (overlay) overlay.classList.add('cc-hidden');

    if (window.ccThinkingInterval) {
      clearInterval(window.ccThinkingInterval);
      window.ccThinkingInterval = null;
    }

    // Canlı süre sayacını durdur
    if (window.ccDurationInterval) {
      clearInterval(window.ccDurationInterval);
      window.ccDurationInterval = null;
    }
  });

  // Düşünme metni güncelleme
  Shiny.addCustomMessageHandler('cc-update-thinking-text', function(data) {
    var textEl = document.getElementById(data.textId);
    if (textEl) {
      textEl.style.opacity = '0';
      setTimeout(function() {
        textEl.textContent = data.message || '';
        textEl.style.opacity = '1';
      }, 200);
    }
  });

  // Durum çubuğu güncelle (ikon + renk destekli)
  Shiny.addCustomMessageHandler('cc-update-status', function(data) {
    var statusEl = document.getElementById(data.statusId);
    var durationEl = document.getElementById(data.durationId);

    durumuYaz(statusEl, data.statusIcon || 'circle', data.status || '', data.statusColor || '#81C784');

    if (durationEl) {
      durationEl.textContent = data.duration || '';
    }
  });

  // Yazı tipi boyutu güncelleme (Ayarlar sayfasından)
  Shiny.addCustomMessageHandler('cc-update-font-size', function(data) {
    var container = document.querySelector('.claude-code-container');
    if (!container) return;
    // Üst seviye content-wrapper'a sınıf ekle
    var wrapper = container.closest('.content-wrapper') || container.closest('.tab-pane') || container;
    wrapper.classList.remove('font-small', 'font-medium', 'font-large', 'font-xlarge');
    wrapper.classList.add('font-' + (data.size || 'medium'));
  });


  // -------------------------------------------------------------------------
  // ARAYÜZ DURUMU GÜNCELLEME (later::later bağlamından güvenli çağrı)
  // shinyjs oturum bulamadığında çökmeyi önlemek için doğrudan DOM günceller.
  // -------------------------------------------------------------------------

  // Akış sonlandırma: düğmeleri güncelle (çalıştır etkinleştir, durdur gizle)
  Shiny.addCustomMessageHandler('cc-finalize-ui', function(data) {
    // Çalıştır düğmesini etkinleştir
    // shinyjs::disable hem disabled özniteliği hem de disabled sınıfı ekler,
    // ikisini de kaldırmak gerekir.
    if (data.runBtnId) {
      var runBtn = document.getElementById(data.runBtnId);
      if (runBtn) {
        runBtn.disabled = false;
        runBtn.removeAttribute('disabled');
        runBtn.classList.remove('disabled');
      }
    }
    // Durdur düğmesini gizle
    if (data.stopBtnId) {
      var stopBtn = document.getElementById(data.stopBtnId);
      if (stopBtn) {
        stopBtn.classList.add('cc-hidden');
      }
    }
  });

  // Eleman metin içeriğini güncelle (dizin yolu vb.)
  Shiny.addCustomMessageHandler('cc-update-element-text', function(data) {
    if (data.elementId) {
      var el = document.getElementById(data.elementId);
      if (el) {
        el.textContent = data.text || '';
      }
    }
  });

  // -------------------------------------------------------------------------
  // KLAVYE KISAYOLLARI VE DÜĞME TIKLAMA YÖNETİMİ
  // -------------------------------------------------------------------------

  function taslakDegisti() {
    delete this._ccGonderilen;
  }

  // Çalıştır düğmesine tıklanmadan önce prompt değerini Shiny'ye gönder
  document.addEventListener('click', function(e) {
    var runBtn = e.target.closest('.cc-run-btn');
    if (runBtn && !runBtn.disabled) {
      // Önce önceki durum çubuğunu temizle
      var container = runBtn.closest('.cc-terminal-panel') || runBtn.closest('.claude-code-container');
      if (container) {
        var statusEl = container.querySelector('.cc-status-text');
        if (statusEl) {
          // Anlık görsel geri bildirim: kullanıcı tıkladığı anda durum çubuğu
          // "Hazırlanıyor..." göstersin. Sunucu workdir doğrulama, doküman
          // bağlamı hazırlama gibi işlemleri synchronous yaptığı için
          // cc-thinking-start mesajı bu işlemler bittiğinde gelir. Bu boşluk
          // UNC ağ paylaşımında birkaç yüz ms tutabilir.
          durumuYaz(statusEl, 'spinner fa-spin', 'Hazırlanıyor...', '#64B5F6');
        }

        var durationEl = container.querySelector('.cc-duration-text');
        if (durationEl) durationEl.textContent = '';

        // Prompt değerini hemen Shiny'ye gönder
        var textarea = container.querySelector('.cc-prompt-input');
        if (textarea) {
          var ns = textarea.id.replace(/prompt_input$/, '');
          var inputId = ns + 'prompt_value';
          textarea._ccGonderilen = textarea.value;
          textarea.addEventListener('input', taslakDegisti, { once: true });
          Shiny.setInputValue(inputId, textarea.value || '', {priority: 'event'});
        }
      }
    }
  }, true);

  // Ctrl+Enter veya Shift+Enter ile gönder
  document.addEventListener('keydown', function(e) {
    if (!e.isComposing && e.repeat && e.key === 'Enter' && (e.target.matches('.cc-msg-action, .cc-run-btn') ||
        (e.target.matches('.cc-prompt-input') && e.target._ccGonderilen !== undefined && !e.shiftKey))) {
      e.preventDefault();
      return;
    }
    // Araç satırları ve başlık düğmeleri klavyeyle de açılır/kapanır.
    if ((e.key === 'Enter' || e.key === ' ') && e.target && e.target.matches &&
        e.target.matches('.cc-tool-section [role="button"]')) {
      e.preventDefault();
      if (!e.repeat && !e.isComposing) e.target.click();
      return;
    }
    if ((e.ctrlKey || e.shiftKey) && e.key === 'Enter' && !e.isComposing) {
      var textarea = e.target;
      if (textarea && textarea.classList.contains('cc-prompt-input')) {
        e.preventDefault();
        var container = textarea.closest('.cc-terminal-panel') || textarea.closest('.claude-code-container');
        if (container) {
          var runBtn = container.querySelector('.cc-run-btn');
          if (runBtn && !runBtn.disabled && !e.repeat) runBtn.click();
        }
      }
    }
  });

  // -------------------------------------------------------------------------
  // ANLIK GÖRSEL GERİ BİLDİRİM - UI GECİKME GİZLEME
  //
  // Shiny observers senkron çalışır. UNC ağ paylaşımındaki dizin listeleme,
  // çalışma dizini hazırlama veya dosya kopyalama gibi işlemler 200ms ile
  // birkaç saniye sürebilir. Bu sürede kullanıcı düğmeye bastığında hiçbir
  // şey olmadığını sanır. Capture-phase tıklama dinleyicileri, Shiny event
  // işleme başlamadan ÖNCE çalışarak anlık görsel geri bildirim verir.
  // Geri bildirim Shiny output güncellemesi DOM'u yeniden çizdiğinde veya
  // bir zamanlayıcı süresi dolduğunda otomatik olarak kaldırılır.
  // -------------------------------------------------------------------------

  document.addEventListener('click', function(e) {
    // 1) Dizin İçeriği yenileme düğmesi: ikon hemen spin animasyonu kazansın
    //    ve içerik alanı kısa süre Yenileniyor... yazsın. Asenkron listeleme
    //    bittiğinde renderUI yeni içeriği yerleştirerek yer tutucuyu siler.
    var refreshBtn = e.target.closest('.cc-refresh-btn');
    if (refreshBtn && !refreshBtn.disabled) {
      var icon = refreshBtn.querySelector('i.fa-sync, i.fa-sync-alt, i');
      if (icon) {
        icon.classList.add('fa-spin');
        setTimeout(function() {
          if (icon) icon.classList.remove('fa-spin');
        }, 4000);
      }

      // En yakın panel içindeki dizin içeriği alanını bul (multi-instance güvenli)
      var panel = refreshBtn.closest('.cc-folder-panel') ||
                  refreshBtn.closest('.claude-code-container') ||
                  document;
      var dirContents = panel.querySelector('[id$="dir_contents_ui"]');
      if (dirContents) {
        dirContents.innerHTML =
          '<p class="cc-dir-empty cc-dir-loading">' +
          '<i class="fas fa-spinner fa-spin"></i> Yenileniyor...' +
          '</p>';
      }
    }

    // 2) Üretilen dosya indirme kartı: anlık olarak "Hazırlanıyor..." göster.
    //    Tarayıcı download başlattığında varsayılan davranış sürdürülür.
    var downloadCard = e.target.closest('.cc-generated-file-card');
    if (downloadCard) {
      var action = downloadCard.querySelector('.cc-generated-file-action');
      if (action && action.getAttribute('data-original-text') === null) {
        action.setAttribute('data-original-text', action.textContent || 'İndir');
        action.textContent = 'Hazırlanıyor...';
        action.classList.add('cc-generated-file-action-loading');
        setTimeout(function() {
          var original = action.getAttribute('data-original-text');
          if (original !== null) {
            action.textContent = original;
            action.removeAttribute('data-original-text');
          }
          action.classList.remove('cc-generated-file-action-loading');
        }, 1500);
      }
    }
  }, true);

})();