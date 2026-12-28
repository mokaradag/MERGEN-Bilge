// Dosya Yolu: www/js/chat_search_modal.js
// Açıklama:   Sohbet içerik arama modalı - açma, kapama, arama ve sonuç gösterme işlemleri.
//             Kayıtlı söyleşilerde tam metin araması yapar.

(function() {
  'use strict';

  // Debounce yardımcısı (çift tetiklenmeyi önle)
  var acan = null;
  var _searchTimeout = null;
  var _lastTerm = '';

  // Modal HTML'ini oluştur ve DOM'a ekle
  function createSearchModal() {
    if (document.getElementById('chat-search-overlay')) return;

    var overlay = document.createElement('div');
    overlay.id = 'chat-search-overlay';
    overlay.className = 'chat-search-overlay mb-belirtec-yuzey';
    // Sade pencere: başlık + kapat, arama alanı, tek satırlık durum ve sonuç satırları.
    overlay.innerHTML =
      '<div class="chat-search-modal" role="dialog" tabindex="-1" aria-modal="true" aria-labelledby="chat-search-title">' +
        '<div class="chat-search-header">' +
          '<h2 id="chat-search-title" class="chat-search-title">Söyleşilerde ara</h2>' +
          '<button type="button" class="chat-search-close" aria-label="Kapat" title="Kapat (Esc)"><i class="fas fa-xmark" aria-hidden="true"></i></button>' +
        '</div>' +
        '<div class="chat-search-field">' +
          '<i class="fas fa-magnifying-glass chat-search-icon" aria-hidden="true"></i>' +
          '<input type="text" class="chat-search-input" placeholder="Söyleşi içeriklerinde ara…" aria-label="Söyleşi içeriklerinde ara" autocomplete="off" />' +
        '</div>' +
        '<div class="chat-search-info" style="display:none;" aria-live="polite">' +
          '<span><span class="chat-search-count">0</span> sonuç</span>' +
          '<span class="chat-search-hint">Açmak için bir söyleşi seçin</span>' +
        '</div>' +
        '<div class="chat-search-loading">' +
          '<span class="chat-search-spinner" aria-hidden="true"></span>' +
          '<span>Aranıyor…</span>' +
        '</div>' +
        '<p class="chat-search-initial">Kayıtlı söyleşilerinizin tüm içeriğinde arar. En az 2 karakter girin.</p>' +
        '<p class="chat-search-empty" aria-live="polite">Sonuç bulunamadı. Farklı anahtar kelimeler deneyin.</p>' +
        '<div class="chat-search-results"></div>' +
      '</div>';

    document.body.appendChild(overlay);

    // Arka plana tıklanınca kapat
    overlay.addEventListener('click', function(e) {
      if (e.target === overlay) {
        closeSearchModal();
      }
    });

    // Modal içi olaylar
    var closeBtn = overlay.querySelector('.chat-search-close');
    closeBtn.addEventListener('click', closeSearchModal);

    var searchInput = overlay.querySelector('.chat-search-input');
    searchInput.addEventListener('input', function() {
      var term = searchInput.value.trim();
      handleSearchInput(term);
    });

    // Esc pencerenin her yerinden kapatır
    overlay.addEventListener('keydown', function(e) {
      if (e.key === 'Tab') {
        var odaklar = Array.from(overlay.querySelectorAll('button, input, [tabindex="0"]'))
          .filter(function (d) { return !d.disabled && d.getClientRects().length; });
        var son = odaklar[odaklar.length - 1];
        if (e.target.matches('.chat-search-modal') || e.target === (e.shiftKey ? closeBtn : son)) {
          e.preventDefault();
          (e.shiftKey ? son : closeBtn).focus();
        }
      }
      if (e.key === 'Escape' && !e.isComposing) {
        e.preventDefault();
        e.stopPropagation();
        closeSearchModal();
      }
    });
  }

  // Arama girişini işle (debounce ile)
  function handleSearchInput(term) {
    // Aynı terim için tekrar arama yapma
    if (term === _lastTerm) return;
    _lastTerm = term;

    clearTimeout(_searchTimeout);

    var overlay = document.getElementById('chat-search-overlay');
    if (!overlay) return;

    var loading = overlay.querySelector('.chat-search-loading');
    var initial = overlay.querySelector('.chat-search-initial');
    var empty = overlay.querySelector('.chat-search-empty');
    var results = overlay.querySelector('.chat-search-results');
    var info = overlay.querySelector('.chat-search-info');

    // Kısa terimler için başlangıç durumuna dön
    if (term.length < 2) {
      loading.classList.remove('active');
      empty.classList.remove('active');
      results.innerHTML = '';
      info.style.display = 'none';
      initial.classList.remove('hidden');
      return;
    }

    // Yükleniyor göster
    initial.classList.add('hidden');
    empty.classList.remove('active');
    results.innerHTML = '';
    info.style.display = 'none';
    loading.classList.add('active');

    // Debounce: 400ms bekle
    _searchTimeout = setTimeout(function() {
      if (typeof Shiny !== 'undefined' && Shiny.setInputValue) {
        Shiny.setInputValue('chat_search_query', {
          term: term,
          nonce: Date.now()
        }, { priority: 'event' });
      }
    }, 400);
  }

  // Modal'ı aç
  function openSearchModal() {
    createSearchModal();
    var overlay = document.getElementById('chat-search-overlay');
    if (!overlay) return;

    if (overlay.classList.contains('active')) return;
    acan = document.activeElement;
    overlay.classList.add('active');
    _lastTerm = '';

    // Durumları sıfırla
    var loading = overlay.querySelector('.chat-search-loading');
    var initial = overlay.querySelector('.chat-search-initial');
    var empty = overlay.querySelector('.chat-search-empty');
    var results = overlay.querySelector('.chat-search-results');
    var info = overlay.querySelector('.chat-search-info');
    var input = overlay.querySelector('.chat-search-input');

    loading.classList.remove('active');
    empty.classList.remove('active');
    initial.classList.remove('hidden');
    results.innerHTML = '';
    info.style.display = 'none';
    input.value = '';

    // Arama kutusuna odaklan
    input.focus();
  }

  // Modal'ı kapat
  function closeSearchModal() {
    var overlay = document.getElementById('chat-search-overlay');
    if (overlay) {
      overlay.classList.remove('active');
      if (acan && acan.isConnected) acan.focus();
      acan = null;
    }
    _lastTerm = '';
    clearTimeout(_searchTimeout);
  }

  // Metindeki arama terimini vurgula
  function highlightTerm(text, term) {
    if (!text || !term) return escapeHtml(text || '');
    var escapedTerm = escapeRegExp(term);
    var regex = new RegExp('(' + escapedTerm + ')', 'gi');
    return text.split(regex).map(function(kisim, i) {
      var metin = escapeHtml(kisim);
      return i % 2 ? '<span class="chat-search-highlight">' + metin + '</span>' : metin;
    }).join('');
  }

  // HTML özel karakterlerini güvenli hale getir
  function escapeHtml(str) {
    var div = document.createElement('div');
    div.textContent = str;
    return div.innerHTML;
  }

  // Önizleme parçasındaki yalnızca eşli Markdown biçim işaretlerini sadeleştirir;
  // kod/operatör ifadelerini (x**2 vb.) bozmaz.
  function sadeMetin(str, terim) {
    const ham = String(str || '');
    const onizle = window.mergenListe?.onizleme;
    if (!onizle) return ham;
    const sade = onizle(ham);
    if (!terim || sade === ham) return sade;
    // Kaynak eşleşmelerini işaretleyip aynı dönüşümden geçir. Silinen
    // veya birleştirme sonucu oluşan eşleşme aynı yerde işaretlenemez.
    const iz = '\uE000';
    const aranan = new RegExp(escapeRegExp(terim), 'gi');
    const sayi = eslesmeSayisi(ham, terim);
    if (ham.includes(iz) || !sayi || sayi !== eslesmeSayisi(sade, terim)) return ham;
    return onizle(ham.replace(aranan, iz)) === sade.replace(aranan, iz) ? sade : ham;
  }

  function eslesmeSayisi(metin, terim) {
    if (!metin || !terim) return 0;
    var eslesmeler = String(metin).match(new RegExp(escapeRegExp(terim), 'gi'));
    return eslesmeler ? eslesmeler.length : 0;
  }

  // Regex özel karakterlerini güvenli hale getir
  function escapeRegExp(str) {
    return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  }

  // Sunucudan gelen arama sonuçlarını işle
  function handleSearchResults(data) {
    var overlay = document.getElementById('chat-search-overlay');
    if (!overlay || !overlay.classList.contains('active')) return;

    var loading = overlay.querySelector('.chat-search-loading');
    var empty = overlay.querySelector('.chat-search-empty');
    var results = overlay.querySelector('.chat-search-results');
    var info = overlay.querySelector('.chat-search-info');
    var initial = overlay.querySelector('.chat-search-initial');
    var countEl = overlay.querySelector('.chat-search-count');

    loading.classList.remove('active');
    initial.classList.add('hidden');

    var term = data.term || '';
    var items = data.results || [];
    var totalCount = data.count || 0;

    if (results.contains(document.activeElement)) overlay.querySelector('.chat-search-input').focus();
    if (items.length === 0) {
      empty.classList.add('active');
      results.innerHTML = '';
      info.style.display = 'none';
      return;
    }

    empty.classList.remove('active');
    countEl.textContent = totalCount;
    info.style.display = 'flex';

    // Sonuç kartlarını oluştur
    var html = '';
    items.forEach(function(item) {
      html += '<div class="chat-search-result-card" role="button" tabindex="0" data-chat-id="' + escapeHtml(item.chat_id) + '">';
      html += '<div class="chat-search-result-header">';
      html += '<span class="chat-search-result-title">' + escapeHtml(item.chat_title || 'Söyleşi') + '</span>';
      html += '<div class="chat-search-result-meta">';
      html += '<span class="chat-search-match-badge">' + escapeHtml(String(item.match_count)) + ' eşleşme</span>';
      html += '</div>';
      html += '</div>';
      html += '<div class="chat-search-snippets">';

      if (item.snippets && item.snippets.length > 0) {
        item.snippets.forEach(function(snippet) {
          var labelClass = snippet.type === 'user' ? 'user-label' : 'ai-label';
          var labelText = snippet.type === 'user' ? 'Soru' : 'Yanıt';
          html += '<div class="chat-search-snippet">';
          html += '<span class="chat-search-snippet-label ' + labelClass + '">' + labelText + '</span>';
          // Zaman damgası varsa göster
          if (snippet.timestamp) {
            html += '<span class="chat-search-snippet-timestamp">' + escapeHtml(snippet.timestamp) + '</span> ';
          }
          var ham = String(snippet.snippet || '');
          var sade = snippet.kod_belirsiz ? ham : sadeMetin(ham, term);
          html += highlightTerm(sade, term);
          html += '</div>';
        });
      }

      html += '</div>';
      html += '</div>';
    });

    results.innerHTML = html;

    // Sonuç kartlarına tıklama olayı ekle
    results.querySelectorAll('.chat-search-result-card').forEach(function(card) {
      function sohbetiAc() {
        var chatId = card.getAttribute('data-chat-id');
        if (chatId && typeof Shiny !== 'undefined' && Shiny.setInputValue) {
          var eskiAcan = acan;
          Shiny.setInputValue('chat_search_load_chat', chatId, { priority: 'event' });
          closeSearchModal();
          if (window.jQuery) {
            var zamanAsimi = null;
            var odakDevret = function() {
              window.clearTimeout(zamanAsimi);
              window.jQuery(document).off('shown.bs.tab.chatSearchFocus', odakDevret);
              var aktif = document.activeElement;
              var gizli = !aktif || aktif === document.body || aktif === eskiAcan ||
                (aktif.getClientRects && !aktif.getClientRects().length);
              if (!gizli) return;
              var hedef = document.querySelector('#user_input, .tab-pane.active .chat-header [tabindex], .tab-pane.active .chat-header button');
              if (hedef && hedef.getClientRects && hedef.getClientRects().length) hedef.focus();
            };
            window.jQuery(document).one('shown.bs.tab.chatSearchFocus', odakDevret);
            zamanAsimi = window.setTimeout(function() {
              window.jQuery(document).off('shown.bs.tab.chatSearchFocus', odakDevret);
            }, 3000);
          }
        }
      }
      card.addEventListener('click', sohbetiAc);
      // Tuş bırakılmadan odağı arama düğmesine döndürme.
      let basilan = null;
      card.addEventListener('blur', function() { basilan = null; });
      card.addEventListener('keydown', function(e) {
        if (e.isComposing || (e.key !== 'Enter' && e.key !== ' ')) return;
        e.preventDefault();
        if (!e.repeat) basilan = e.key;
      });
      card.addEventListener('keyup', function(e) {
        const ac = !e.isComposing && basilan === e.key && document.activeElement === card;
        basilan = null;
        if (ac) sohbetiAc();
      });
    });
  }

  // Shiny mesaj handler'ı kaydet
  $(document).ready(function() {
    // Modal'ı oluştur (sayfa yüklendiğinde)
    createSearchModal();

    // Sunucudan gelen arama sonuçlarını dinle
    if (typeof Shiny !== 'undefined') {
      Shiny.addCustomMessageHandler('chatSearchResults', handleSearchResults);
    }
  });

  // Global erişim için fonksiyonları dışa aktar
  window.openChatSearchModal = openSearchModal;
  window.closeChatSearchModal = closeSearchModal;
})();