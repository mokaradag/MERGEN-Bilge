// =============================================================================
// Dosya Yolu: www/js/claude_code_streaming.js
// Açıklama: Claude Code canlı akış desteği. Kabuk komutları, dosya işlemleri
//           ve metin parçalarını gerçek zamanlı görüntüler. Kabuk görünürlüğü
//           açma/kapama düğmesi ve dosya önizleme mantığını içerir.
// =============================================================================

(function() {
  'use strict';

  // ---------------------------------------------------------------------------
  // KABUK GÖRÜNÜRLÜK DURUMU
  // window.ccToggleShellVisibility ve handleToolUseChunk kapsamlarından
  // erişilen modül-yerel durum. Strict mode'da bildirilmemiş değişkene
  // erişmek ReferenceError fırlatır; bu olursa handleToolUseChunk yarıda
  // kesilir ve canlı araç bloğu .cc-tool-section'a hiç eklenmez. Sonuç:
  // bölüm başlığı "ARAÇ KULLANIMLARI (0)" şeklinde boş kalır ve bloklar
  // ancak cc-stream-end finalToolUsesHtml düştüğünde toplu görünür.
  // Varsayılan true: kabuk komutları başlangıçta görünür.
  var shellVisible = true;

  // ---------------------------------------------------------------------------
  // ORTAK KODLAMA YARDIMCISI
  // Asıl mojibake onarımı www/js/encoding_utils.js içindedir. Bu dosyada
  // yalnızca Bilge Yolaç'a özgü geriye uyumlu sarmalayıcılar tutulur.
  // ---------------------------------------------------------------------------
  function getEncodingHelper() {
    return window.MergenEncoding || {};
  }

  function fixMojibake(text) {
    var helper = getEncodingHelper();
    if (typeof helper.fixMojibake === 'function') {
      return helper.fixMojibake(text);
    }
    return text;
  }

  function fixMojibakeText(text) {
    var helper = getEncodingHelper();
    if (typeof helper.fixMojibakeText === 'function') {
      return helper.fixMojibakeText(text);
    }
    return text;
  }

  function normalizeMojibakeText(text) {
    var helper = getEncodingHelper();
    if (typeof helper.normalizeText === 'function') {
      return helper.normalizeText(text);
    }
    return fixMojibakeText(fixMojibake(text));
  }

  // Eski çağrı noktaları için global isimleri koru.
  window.ccFixMojibake = window.ccFixMojibake || fixMojibake;
  window.ccFixMojibakeText = window.ccFixMojibakeText || fixMojibakeText;

  function fixHtmlMojibake(html) {
    var helper = getEncodingHelper();
    if (typeof helper.fixHtmlTextMojibake === 'function') {
      return helper.fixHtmlTextMojibake(html);
    }

    if (!html || typeof html !== 'string') return html;
    return html.replace(/>([^<]+)</g, function(match, textContent) {
      return '>' + normalizeMojibakeText(textContent) + '<';
    });
  }

  // KABUK GÖRÜNÜRLÜĞÜNÜ AÇ/KAPA
  window.ccToggleShellVisibility = function(el) {
    shellVisible = !shellVisible;
    kabukGorunumunuGuncelle(document);
  };

  function kabukGorunumunuGuncelle(kap) {
    for (var blok of kap.querySelectorAll('.cc-shell-block')) {
      blok.classList.toggle('cc-shell-hidden', !shellVisible);
    }
    for (var dugme of kap.querySelectorAll('.cc-shell-visibility-toggle')) {
      var etiket = shellVisible ? 'Kabuk komutlarını gizle' : 'Kabuk komutlarını göster';
      dugme.title = etiket;
      dugme.setAttribute('aria-label', etiket);
      dugme.classList.toggle('cc-shell-toggle-off', !shellVisible);
      dugme.setAttribute('aria-expanded', String(shellVisible));
    }
  }
  window.MergenClaudeCode = window.MergenClaudeCode || {};
  window.MergenClaudeCode.kabukEsitle = kabukGorunumunuGuncelle;

  // CANLI AKIŞ PARÇASI EKLEME
  Shiny.addCustomMessageHandler('cc-stream-chunk', function(data) {
    var target = document.getElementById(data.target);
    if (!target) return;
    var w = target.closest('.cc-output-wrapper');
    var dipte = !w || (w.scrollHeight - w.scrollTop - w.clientHeight <= 64);

    // Karşılama ekranını gizle
    if (data.welcomeId) {
      var welcome = document.getElementById(data.welcomeId);
      if (welcome && welcome.classList.contains('cc-welcome-active')) {
        welcome.classList.remove('cc-welcome-active');
      }
    }

    var tip = data.chunkType || '';

    if (tip === 'tool_use') {
      // Yeni araç kullanımı bloğu ekle
      handleToolUseChunk(target, data);
    } else if (tip === 'tool_result') {
      // Mevcut araç bloğuna sonucu ekle
      handleToolResultChunk(target, data);
    } else if (tip === 'text_delta') {
      // Metin parçası (stream-json formatından anlık gelen token)
      handleTextDeltaChunk(target, data);
    } else if (tip === 'tool_input_delta') {
      // Araç girdisi delta (komut bilgisi parça parça geliyor)
      handleToolInputDelta(target, data);
    } else if (tip === 'content_block_stop') {
      // İçerik bloğu tamamlandı
      handleContentBlockStop(target, data);
    } else if (tip === 'text' || tip === 'raw_text' || tip === 'result') {
      // Eski format: tam metin parçası
      handleTextChunk(target, data);
    }

    // Otomatik kaydır
    scrollToBottom(target, dipte);
  });

  // ---------------------------------------------------------------------------
  // ARAÇ KULLANIMI BLOĞU EKLEME
  // Yeni bir kabuk komutu veya dosya işlemi bloğu oluşturur.
  // ---------------------------------------------------------------------------
  function handleToolUseChunk(target, data) {
    // Aktif mesaj konteynerini bul veya oluştur
    var msgContainer = getOrCreateStreamingMessage(target, data);

    // Araç bölümünü bul veya oluştur
    var toolSection = msgContainer.querySelector('.cc-tool-section');
    if (!toolSection) {
      toolSection = document.createElement('div');
      toolSection.className = 'cc-tool-section';
      toolSection.innerHTML =
        '<div class="cc-tool-section-header">' +
        '<i class="fas fa-cogs"></i> Araç Kullanımları ' +
        '<span class="cc-tool-count">(0)</span>' +
        '<span class="cc-tool-toggle-all" role="button" tabindex="0" aria-expanded="true" onclick="window.ccToggleAllTools(this)" ' +
        'title="Tüm araç sonuçlarını gizle" aria-label="Tüm araç sonuçlarını gizle"><i class="fas fa-eye"></i></span>' +
        '<span class="cc-shell-visibility-toggle" role="button" tabindex="0" aria-expanded="true" ' +
        'onclick="window.ccToggleShellVisibility(this)" ' +
        'title="Kabuk komutlarını gizle" aria-label="Kabuk komutlarını gizle">' +
        '<i class="fas fa-terminal"></i></span>' +
        '</div>';
      kabukGorunumunuGuncelle(toolSection);
      // Araç bölümünü mesaj gövdesinin önüne ekle
      var body = msgContainer.querySelector('.cc-message-body');
      if (body) {
        msgContainer.insertBefore(toolSection, body);
      } else {
        msgContainer.appendChild(toolSection);
      }
    }

    // HTML parçasını ekle
    if (data.html) {
      var wrapper = document.createElement('div');
      wrapper.innerHTML = fixHtmlMojibake(data.html);
      var block = wrapper.firstElementChild;
      if (block) {
        if (!shellVisible) block.classList.add('cc-shell-hidden');
        toolSection.appendChild(block);
        var tumu = toolSection.querySelector('.cc-tool-toggle-all');
        if (tumu && tumu.getAttribute('aria-expanded') === 'false' && block.querySelector('.cc-tool-result:not(.cc-tool-result-hidden)')) {
          window.ccToggleAllTools(tumu);
        }
        var countEl = toolSection.querySelector('.cc-tool-count');
        if (countEl) countEl.textContent = '(' + toolSection.querySelectorAll('.cc-tool-block').length + ')';
      }
    }
  }

  // ---------------------------------------------------------------------------
  // ARAÇ SONUCU GÜNCELLEME
  // Mevcut araç bloğunun sonuç alanını günceller.
  // ---------------------------------------------------------------------------
  function findToolBlockById(target, toolId) {
    if (!target || !toolId) return null;

    var blocks = target.querySelectorAll('.cc-tool-block[data-tool-id]');
    for (var i = 0; i < blocks.length; i++) {
      if (blocks[i].getAttribute('data-tool-id') === toolId) {
        return blocks[i];
      }
    }

    return null;
  }

  function handleToolResultChunk(target, data) {
    var aracId = data.toolId || '';
    if (!aracId) return;

    // Araç bloğunu ID ile bul
    var block = findToolBlockById(target.querySelector('#cc-streaming-msg'), aracId);
    if (!block) return;

    // Durum ikonunu güncelle (çalışıyor -> tamamlandı)
    var statusEl = block.querySelector('.cc-tool-status');
    if (statusEl) {
      statusEl.innerHTML = '<i class="fas fa-check cc-status-ton-success" aria-hidden="true"></i>';
      statusEl.classList.remove('cc-tool-running');
      statusEl.classList.add('cc-tool-done');
    }

    // Sonuç alanını güncelle
    var resultDiv = block.querySelector('.cc-tool-result');
    if (resultDiv && data.html) {
      resultDiv.classList.remove('cc-tool-result-pending');
      resultDiv.innerHTML = fixHtmlMojibake(data.html);
    }
  }

  // ---------------------------------------------------------------------------
  // METİN DELTA PARCASI (stream-json formatı)
  // Metin tokenlerini anlık olarak asistan mesajının gövdesine ekler.
  // ---------------------------------------------------------------------------
  function handleTextDeltaChunk(target, data) {
    var msgContainer = getOrCreateStreamingMessage(target, data);
    var body = msgContainer.querySelector('.cc-message-body');
    if (!body) return;

    // Ham metni biriktir (mojibake varsa düzelt)
    var currentText = body.getAttribute('data-raw-text') || '';
    currentText += normalizeMojibakeText(data.html || '');
    body.setAttribute('data-raw-text', currentText);

    // Basit metin olarak göster (son biçimleme cc-stream-end ile yapılır)
    body.innerHTML = simpleMarkdownToHtml(currentText);
  }

  // ---------------------------------------------------------------------------
  // ARAÇ GİRDİSİ DELTA
  // Araç girdisi JSON parçasını biriktirerek komut bilgisini günceller.
  // Bu sayede kabuk komutu yazılırken kullanıcı canlı olarak görebilir.
  // ---------------------------------------------------------------------------
  function handleToolInputDelta(target, data) {
    var msgContainer = target.querySelector('#cc-streaming-msg');
    if (!msgContainer) return;

    // Son araç bloğunu bul
    var toolBlocks = msgContainer.querySelectorAll('.cc-tool-block');
    if (toolBlocks.length === 0) return;
    var lastBlock = toolBlocks[toolBlocks.length - 1];

    // JSON parçasını biriktir
    var currentJson = lastBlock.getAttribute('data-input-json') || '';
    currentJson += normalizeMojibakeText(data.html || '');
    lastBlock.setAttribute('data-input-json', currentJson);

    // Komutu canlı göster (JSON tamamlanmamış olsa da)
    var komut = extractCommandFromPartialJson(currentJson);
    if (komut) {
      var cmdEl = lastBlock.querySelector('.cc-tool-command');
      if (!cmdEl) {
        // Komut alanı yoksa oluştur
        var contentDiv = lastBlock.querySelector('.cc-tool-content');
        if (!contentDiv) {
          contentDiv = document.createElement('div');
          contentDiv.className = 'cc-tool-content cc-shell-content';
          var resultDiv = lastBlock.querySelector('.cc-tool-result');
          if (resultDiv) {
            lastBlock.insertBefore(contentDiv, resultDiv);
          } else {
            lastBlock.appendChild(contentDiv);
          }
        }
        contentDiv.innerHTML =
          '<code class="cc-tool-command cc-shell-command">' +
          '<span class="cc-shell-prompt">$ </span>' +
          '<span class="cc-cmd-text"></span>' +
          '<span class="cc-typing-cursor">|</span>' +
          '</code>';
        cmdEl = contentDiv.querySelector('.cc-cmd-text');
      } else {
        // Mevcut komut elemanı - sadece metin kısmını güncelle
        var cmdText = cmdEl.querySelector('.cc-cmd-text');
        if (cmdText) cmdEl = cmdText;
      }
      if (cmdEl) {
        cmdEl.textContent = komut;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // İÇERİK BLOĞU TAMAMLANDI
  // Araç girdisi deltası tamamlandığında son durumu günceller.
  // ---------------------------------------------------------------------------
  function handleContentBlockStop(target, data) {
    var msgContainer = target.querySelector('#cc-streaming-msg');
    if (!msgContainer) return;

    // Yazma imlecini kaldır
    var cursors = msgContainer.querySelectorAll('.cc-typing-cursor');
    cursors.forEach(function(c) { c.remove(); });

    // Son araç bloğunun girdisini tamamla
    var toolBlocks = msgContainer.querySelectorAll('.cc-tool-block');
    if (toolBlocks.length === 0) return;
    var lastBlock = toolBlocks[toolBlocks.length - 1];

    var inputJson = lastBlock.getAttribute('data-input-json') || '';
    if (inputJson) {
      // JSON tamamlandı - dosya yolunu veya aramayı göster
      try {
        var parsed = JSON.parse(inputJson);
        updateToolBlockWithInput(lastBlock, parsed);
      } catch (e) {
        // JSON ayrıştırılamazsa mevcut görünümü koru
      }
      lastBlock.removeAttribute('data-input-json');
    }
  }

  // ---------------------------------------------------------------------------
  // ARAÇ BLOĞUNU GİRDİ İLE GÜNCELLE
  // Tamamlanmış araç girdisine göre dosya yolu, arama deseni vb. gösterir.
  // ---------------------------------------------------------------------------
  function updateToolBlockWithInput(block, input) {
    var toolType = block.getAttribute('data-tool-type') || 'other';
    var contentDiv = block.querySelector('.cc-tool-content');

    if (toolType === 'file_read' && (input.path || input.file_path)) {
      // Dosya okuma - dosya yolunu göster
      if (!contentDiv) {
        contentDiv = document.createElement('div');
        contentDiv.className = 'cc-tool-content';
        var resultDiv = block.querySelector('.cc-tool-result');
        if (resultDiv) block.insertBefore(contentDiv, resultDiv);
        else block.appendChild(contentDiv);
      }
      contentDiv.innerHTML =
        '<span class="cc-tool-path">' +
        '<i class="fas fa-file-code cc-tool-path-icon"></i> ' +
        escapeHtml(normalizeMojibakeText(input.path || input.file_path)) +
        '</span>';

    } else if (toolType === 'file_write' && (input.path || input.file_path)) {
      // Dosya yazma - dosya yolu ve önizleme
      if (!contentDiv) {
        contentDiv = document.createElement('div');
        contentDiv.className = 'cc-tool-content';
        var resultDiv = block.querySelector('.cc-tool-result');
        if (resultDiv) block.insertBefore(contentDiv, resultDiv);
        else block.appendChild(contentDiv);
      }
      var html = '<span class="cc-tool-path">' +
        '<i class="fas fa-pen cc-tool-path-icon"></i> ' +
        escapeHtml(normalizeMojibakeText(input.path || input.file_path)) + '</span>';

      // Dosya içeriği önizlemesi
      var fileContent = normalizeMojibakeText(input.content || input.new_content || '');
      if (fileContent) {
        var lines = fileContent.split('\n');
        var preview = lines.slice(0, 10).join('\n');
        if (lines.length > 10) {
          preview += '\n... (+' + (lines.length - 10) + ' satır daha)';
        }
        html += '<div class="cc-file-preview">' +
          '<div class="cc-file-preview-header">' +
          '<i class="fas fa-eye"></i> Dosya Önizlemesi</div>' +
          '<pre class="cc-file-preview-content">' +
          escapeHtml(preview) + '</pre></div>';
      }
      contentDiv.innerHTML = html;

    } else if (toolType === 'search' && (input.pattern || input.query)) {
      // Arama
      if (!contentDiv) {
        contentDiv = document.createElement('div');
        contentDiv.className = 'cc-tool-content';
        var resultDiv = block.querySelector('.cc-tool-result');
        if (resultDiv) block.insertBefore(contentDiv, resultDiv);
        else block.appendChild(contentDiv);
      }
      contentDiv.innerHTML =
        '<span class="cc-tool-path">' +
        '<i class="fas fa-search cc-tool-path-icon"></i> ' +
        escapeHtml(normalizeMojibakeText(input.pattern || input.query)) + '</span>';
    }
    // bash komutu zaten handleToolInputDelta ile gösterildi
  }

  // ---------------------------------------------------------------------------
  // METİN PARCASI EKLEME (eski format)
  // Tam metin parçalarını mevcut asistan mesajının gövdesine ekler.
  // ---------------------------------------------------------------------------
  function handleTextChunk(target, data) {
    var msgContainer = getOrCreateStreamingMessage(target, data);
    var body = msgContainer.querySelector('.cc-message-body');
    if (!body) return;

    // Metni birikimli olarak ekle
    var currentText = body.getAttribute('data-raw-text') || '';
    currentText += normalizeMojibakeText(data.html || '');
    body.setAttribute('data-raw-text', currentText);

    body.innerHTML = simpleMarkdownToHtml(currentText);
  }

  // ---------------------------------------------------------------------------
  // AKIŞ MESAJ KONTEYNERİ
  // Aktif akış mesajını bulur veya yeni bir tane oluşturur.
  // ---------------------------------------------------------------------------
  // Yanıt başlığındaki sabit marka avatarı (claude_code.js tanımlar).
  function markaAvatari() {
    return (window.MergenClaudeCode && window.MergenClaudeCode.markaAvatari) || '';
  }

  function getOrCreateStreamingMessage(target, data) {
    var streamingId = 'cc-streaming-msg';
    var existing = target.querySelector('#' + streamingId);
    if (existing) return existing;

    // Yeni asistan mesajı oluştur
    var msgDiv = document.createElement('div');
    msgDiv.id = streamingId;
    msgDiv.className = 'cc-message cc-message-assistant cc-message-streaming';

    // Başlık
    var charName = normalizeMojibakeText(data.characterName || 'Claude Code');
    var timestamp = normalizeMojibakeText(data.timestamp || '');
    var headerHtml = '<div class="cc-message-header">' + markaAvatari() +
      '<span class="cc-message-sender">' + charName + '</span>' +
      '<span class="cc-message-time">' + timestamp + '</span>' +
      '<span class="cc-streaming-indicator"><i class="fas fa-circle-notch fa-spin"></i></span>' +
      '</div>';

    // Gövde
    var bodyHtml = '<div class="cc-message-body"></div>';

    msgDiv.innerHTML = headerHtml + bodyHtml;
    target.appendChild(msgDiv);

    return msgDiv;
  }

  // AKIŞ TAMAMLANDI
  Shiny.addCustomMessageHandler('cc-stream-end', function(data) {
    var target = document.getElementById(data.target);
    if (!target) return;
    var w = target.closest('.cc-output-wrapper');
    var dipte = !w || (w.scrollHeight - w.scrollTop - w.clientHeight <= 64);

    var streamingMsg = target.querySelector('#cc-streaming-msg');

    // Akış mesajı hiç oluşturulamadıysa ve son içerik varsa,
    // yedek olarak tamamlanmış bir mesaj oluştur
    if (!streamingMsg && data.finalContent) {
      streamingMsg = document.createElement('div');
      streamingMsg.className = 'cc-message cc-message-assistant';
      var charName = data.characterName || 'Claude Code';
      var headerHtml = '<div class="cc-message-header">' + markaAvatari() +
        '<span class="cc-message-sender">' + charName + '</span>' +
        '</div>';
      streamingMsg.innerHTML = headerHtml + '<div class="cc-message-body"></div>';
      target.appendChild(streamingMsg);
    }

    if (streamingMsg) {
      // Akış ID sini kaldır (artık tamamlanmış mesaj)
      streamingMsg.removeAttribute('id');
      streamingMsg.classList.remove('cc-message-streaming');

      // Akış göstergesini kaldır
      var indicator = streamingMsg.querySelector('.cc-streaming-indicator');
      if (indicator) indicator.remove();

      // Süre bilgisi ekle
      if (data.duration) {
        var header = streamingMsg.querySelector('.cc-message-header');
        if (header) {
          var durationSpan = document.createElement('span');
          durationSpan.className = 'cc-message-duration';
          durationSpan.textContent = String(data.duration).replace('.', ',') + ' sn';
          header.appendChild(durationSpan);
        }
      }

      // Mesaj eylemleri (kopyala, yeniden çalıştır) akış bitince eklenir.
      var eylemBasligi = streamingMsg.querySelector('.cc-message-header');
      var mcc = window.MergenClaudeCode;
      if (eylemBasligi && mcc && mcc.eylemCubugu && !streamingMsg.querySelector('.cc-message-actions')) {
        eylemBasligi.insertAdjacentHTML('beforeend', mcc.eylemCubugu('assistant'));
      }

      // ARAÇ KULLANIMLARI bölümünü güvene al:
      // Canlı akış chunk'ları araç bloklarını eksik veya hiç yayınlamadıysa
      // ya da on-prem LLM proxy varyantı tool_use'ları farklı biçimde
      // emit ettiyse, sunucudan gelen final HTML ile mevcut/eksik bölümü
      // yeniden kur. data.finalToolUsesHtml boş string ise hiçbir bölüm
      // oluşturulmaz; sunucu zaten "araç kullanımı tespit edilmedi" durumu
      // için boş gönderir.
      if (typeof data.finalToolUsesHtml === 'string') {
        var existingSection = streamingMsg.querySelector('.cc-tool-section');
        var topluGizli = existingSection?.querySelector('.cc-tool-toggle-all')?.getAttribute('aria-expanded') === 'false';
        var trimmedFinal = data.finalToolUsesHtml.replace(/^\s+|\s+$/g, '');

        if (trimmedFinal.length > 0) {
          // Var olan canlı akış bölümünü kaldır ve sunucudan gelen final
          // HTML ile değiştir. Böylece sayaç gerçek tool_use sayısını yansıtır.
          var odak = document.activeElement;
          var secici = '';
          var aracKimligi = null;
          if (existingSection && existingSection.contains(odak)) {
            if (odak.matches('.cc-shell-visibility-toggle')) secici = '.cc-shell-visibility-toggle';
            else if (odak.matches('.cc-tool-toggle-all')) secici = '.cc-tool-toggle-all';
            else if (odak.matches('.cc-tool-header')) {
              aracKimligi = odak.closest('.cc-tool-block').getAttribute('data-tool-id') || '';
            }
          }
          if (existingSection) existingSection.remove();

          var wrapper = document.createElement('div');
          wrapper.innerHTML = fixHtmlMojibake(trimmedFinal);
          var newSection = wrapper.firstElementChild;

          if (newSection) {
            var bodyEl = streamingMsg.querySelector('.cc-message-body');
            if (bodyEl) {
              streamingMsg.insertBefore(newSection, bodyEl);
            } else {
              streamingMsg.appendChild(newSection);
            }
            kabukGorunumunuGuncelle(newSection);
            var toplu = newSection.querySelector('.cc-tool-toggle-all');
            if (topluGizli && toplu?.getAttribute('aria-expanded') === 'true') window.ccToggleAllTools(toplu);
            if (secici || aracKimligi !== null) {
              var blok = findToolBlockById(newSection, aracKimligi);
              var hedef = secici ? newSection.querySelector(secici) : blok && blok.querySelector('.cc-tool-header');
              if (!hedef || hedef.tabIndex < 0 || !hedef.getClientRects().length) {
                hedef = newSection.querySelector('.cc-shell-visibility-toggle');
              }
              if (hedef) hedef.focus();
            }
          }
        } else if (existingSection) {
          // Sunucu gerçek tool_use bulamadı; eğer canlı akış boş bir araç
          // bölümü bıraktıysa (hiç blok olmadan) bunu kaldır ki kullanıcı
          // yanıltıcı bir (0) sayaç görmesin.
          var liveBlocks = existingSection.querySelectorAll('.cc-tool-block');
          if (!liveBlocks || liveBlocks.length === 0) {
            existingSection.remove();
          }
        }
      }

      // Mesaj gövdesini son içerikle güncelle; kopyalanabilir metin yoksa Kopyala'yı kaldır
      var body = streamingMsg.querySelector('.cc-message-body');
      if (body && data.finalContent) {
        body.innerHTML = fixHtmlMojibake(data.finalContent);
        body.removeAttribute('data-raw-text');
      }
      if (body && !window.extractMessageTextFromNode(body).trim()) {
        var kopyala = streamingMsg.querySelector('[data-cc-eylem="kopyala"]');
        if (kopyala) kopyala.remove();
      }

      // Araç bloklarındaki bekleyen sonuçları temizle
      for (var r of streamingMsg.querySelectorAll('.cc-tool-result-pending')) {
        var baslik = r.closest('.cc-tool-block')?.querySelector('.cc-tool-header');
        r.remove();
        if (!baslik) continue;
        if (document.activeElement === baslik) baslik.closest('.cc-tool-section')?.querySelector('.cc-shell-visibility-toggle')?.focus();
        baslik.removeAttribute('role');
        baslik.removeAttribute('tabindex');
        baslik.removeAttribute('aria-expanded');
        baslik.querySelector('.cc-tool-toggle-icon')?.remove();
      }
      for (var bolum of streamingMsg.querySelectorAll('.cc-tool-section')) {
        if (bolum.querySelector('.cc-tool-result')) {
          mcc.topluAracDurumunuYaz(bolum);
          continue;
        }
        var tumu = bolum.querySelector('.cc-tool-toggle-all');
        if (tumu && document.activeElement === tumu) bolum.querySelector('.cc-shell-visibility-toggle')?.focus();
        tumu?.remove();
      }

      streamingMsg.querySelectorAll('.cc-tool-running').forEach(function(s) {
        s.innerHTML = '<i class="fas fa-check cc-status-ton-success" aria-hidden="true"></i>';
        s.classList.remove('cc-tool-running');
        s.classList.add('cc-tool-done');
      });
    }

    if (streamingMsg?.contains(document.activeElement)) {
      document.activeElement.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    } else scrollToBottom(target, dipte);
  });

  // ---------------------------------------------------------------------------
  // YARDIMCI: KISMI JSON'DAN KOMUT ÇIKARMA
  // Henüz tamamlanmamış JSON'dan "command" alanını çıkarmaya çalışır.
  // ---------------------------------------------------------------------------
  function extractCommandFromPartialJson(partialJson) {
    // Tamamlanmış JSON ise ayrıştır
    try {
      var obj = JSON.parse(partialJson);
      return obj.command || obj.cmd || null;
    } catch (e) {
      // Tamamlanmamış - regex ile çıkarmayı dene
      var match = partialJson.match(/"(?:command|cmd)"\s*:\s*"((?:[^"\\]|\\.)*)"/);
      if (match) return match[1].replace(/\\"/g, '"').replace(/\\\\/g, '\\');

      // Hala yazılıyor olabilir - açık tırnak arasındaki metni al
      var partialMatch = partialJson.match(/"(?:command|cmd)"\s*:\s*"((?:[^"\\]|\\.)*)$/);
      if (partialMatch) return partialMatch[1].replace(/\\"/g, '"').replace(/\\\\/g, '\\');

      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // YARDIMCI: HTML KAÇIŞ
  // ---------------------------------------------------------------------------
  function escapeHtml(text) {
    var div = document.createElement('div');
    div.textContent = text;
    return div.innerHTML;
  }

  // Model/CLI metni veridir: ortak güvenli kaçış (MergenMarkdownSafety)
  // tercih edilir; biçimlendirme yalnızca kaçışlı metin üzerinde çalışır.
  function escapeModelText(text) {
    var safety = window.MergenMarkdownSafety;
    if (safety && typeof safety.escapeHtml === 'function') {
      return safety.escapeHtml(text);
    }
    return escapeHtml(text);
  }

  // ---------------------------------------------------------------------------
  // YARDIMCI: BASİT MARKDOWN -> HTML DÖNÜŞÜMÜ
  // Akış sırasında ham metni okunabilir HTML'e çevirir.
  // ---------------------------------------------------------------------------
  function simpleMarkdownToHtml(text) {
    if (!text) return '';

    text = fixMojibakeText(text);

    // Kod bloklarını koru (```)
    var codeBlocks = [];
    text = text.replace(/```(\w*)\n([\s\S]*?)```/g, function(match, lang, code) {
      var idx = codeBlocks.length;
      codeBlocks.push('<pre class="cc-code-block"><code>' + escapeModelText(code.trim()) + '</code></pre>');
      return '___CODE_BLOCK_' + idx + '___';
    });

    // Kod bloğu dışındaki ham HTML de etkisiz metne çevrilir.
    text = escapeModelText(text);

    // Satır içi kod
    text = text.replace(/`([^`]+)`/g, '<code>$1</code>');

    // Kalın
    text = text.replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');

    // İtalik
    text = text.replace(/\*(.+?)\*/g, '<em>$1</em>');

    // Başlıklar
    text = text.replace(/^### (.+)$/gm, '<h4>$1</h4>');
    text = text.replace(/^## (.+)$/gm, '<h3>$1</h3>');
    text = text.replace(/^# (.+)$/gm, '<h2>$1</h2>');

    // Satır sonlarını <br> ile değiştir (paragraf ayrımı)
    text = text.replace(/\n\n/g, '</p><p>');
    text = text.replace(/\n/g, '<br>');

    // Kod bloklarını geri koy
    for (var i = 0; i < codeBlocks.length; i++) {
      text = text.replace('___CODE_BLOCK_' + i + '___', codeBlocks[i]);
    }

    return '<p>' + text + '</p>';
  }

  // ---------------------------------------------------------------------------
  // YARDIMCI: ALT KAYDIRMA
  // ---------------------------------------------------------------------------
  function scrollToBottom(target, dipte) {
    var wrapper = target.closest('.cc-output-wrapper');
    if (wrapper && (dipte || !target.contains(document.activeElement))) wrapper.scrollTop = wrapper.scrollHeight;
  }

})();