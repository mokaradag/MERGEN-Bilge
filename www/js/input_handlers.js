// www/js/input_handlers.js
// Bu dosya kullanıcı girdilerini, klavye kısayollarını ve gönderme butonunu yönetir.

$(document).ready(function() {
  // Sohbet giriş seçicilerini tek yerde tut.
  const CHAT_INPUT_SELECTOR = '#user_input, .chat-input, textarea[name="user_input"]';

  function getChatInputElement(context) {
    if (context && context.matches && context.matches(CHAT_INPUT_SELECTOR)) {
      return context;
    }
    return document.querySelector(CHAT_INPUT_SELECTOR);
  }

  window.MERGEN_CHAT_INPUT_SELECTOR = CHAT_INPUT_SELECTOR;
  window.getMergenChatInputElement = function(context) {
    return getChatInputElement(context);
  };

  function getChatInputValue($input) {
    if (!$input || !$input.length) return '';
    return $input.val() || '';
  }

  function hasFilePromptContext() {
    return $('#file_prompt_indicator_ui').children().length > 0;
  }

  function refreshChatInput(inputEl) {
    if (inputEl && typeof window.adjustTextareaHeight === 'function') {
      window.adjustTextareaHeight(inputEl);
    }
    if (typeof window.updateCharCounter === 'function') {
      window.updateCharCounter();
    }
    // Programatik değişiklik (Escape, gönderim sonrası temizleme) 'input' olayı
    // yaymaz; geri yüklenen istem sahipliği burada uzlaştırılır.
    if (window.MergenBekleyenIstem && typeof window.MergenBekleyenIstem.girdiDegisti === 'function') {
      window.MergenBekleyenIstem.girdiDegisti();
    }
  }

  function clearChatInput($input) {
    $input.val('');
    refreshChatInput($input[0]);
  }

  function sendPromptFromInput(inputEl) {
    // İyimser bekleyen balon modülü (chat_pending_message.js) varsa kullanılır.
    const bekleyen = window.MergenBekleyenIstem;
    if ($('#send_stop_btn').hasClass('stop-mode') || (bekleyen && bekleyen.varMi())) {
      return false;
    }

    const $input = $(getChatInputElement(inputEl));
    const promptText = getChatInputValue($input);

    if (promptText.trim().length === 0 && !hasFilePromptContext()) {
      if (typeof window.showToast === 'function') {
        window.showToast('Lütfen bir mesaj yazın.', 'warning');
      }
      return false;
    }

    if (typeof Shiny === 'undefined' || typeof Shiny.setInputValue !== 'function' ||
        Shiny.shinyapp?.isConnected?.() === false) {
      if (typeof window.showToast === 'function') {
        window.showToast('Gönderim için Shiny bağlantısı henüz hazır değil.', 'warning');
      }
      return false;
    }

    // Sunucudaki nchar(type = "chars") gibi ham Unicode karakterlerini say.
    if (promptText.length > 20000 && Array.from(promptText).length > 20000) {
      window.showToast?.('Mesaj çok uzun. Lütfen 20.000 karakterle sınırlayın.', 'warning');
      return false;
    }
    const istemKimligi = bekleyen ? bekleyen.ekle(promptText) : undefined;

    // sahip_nesli: istemin yazıldığı oturum sahibi nesli; sunucu eski nesilli
    // istemi yeni sahip adına işlemez.
    Shiny.setInputValue("send_prompt_from_js", {
      text: promptText,
      client_id: istemKimligi,
      sahip_nesli: window.mergenIstemSahipNesli || 0
    }, { priority: "event" });

    clearChatInput($input);
    $input.focus();

    if (typeof window.scrollToBottom === 'function') window.scrollToBottom(true);

    return true;
  }

  // Textarea başlangıç durumunu gerçek UI sözleşmesine göre hazırla.
  const chatInput = getChatInputElement();
  if (chatInput) {
    refreshChatInput(chatInput);
    const alan = chatInput.closest?.('.input-container');
    if (alan && window.ResizeObserver) {
      new ResizeObserver(function() {
        if (alan.offsetHeight) alan.parentElement.style.setProperty('--mb-composer-height', alan.offsetHeight + 'px');
      }).observe(alan);
    }
  }

  // Gecikmeli (Debounced) giriş işleyicisi
  const debouncedInputHandler = (typeof debounce === 'function') ? debounce(function(element) {
      refreshChatInput(element);
  }, 300) : function() {};
  
  $(document).on('input', CHAT_INPUT_SELECTOR, function() { 
      debouncedInputHandler(this);
  });

  // Gönder butonu işleyicisi
  $(document).on('click', '#send_stop_btn', function(event) {
    if ($(this).hasClass('stop-mode')) {
      return;
    }
    event.preventDefault();
    sendPromptFromInput(getChatInputElement());
  });

  // Eylemi yalnız tuşun basıldığı düzenleyici sahiplenir. Pencereden dönen
  // odağın aldığı tuş bırakma olayı taslağı değiştiremez.
  $(document).on('keydown', CHAT_INPUT_SELECTOR, function(e) {
    if (e.isDefaultPrevented() || e.originalEvent?.isComposing || e.which === 229) return;
    if (e.key !== 'Escape' && (e.key !== 'Enter' || e.shiftKey)) return;
    if (e.key === 'Escape' && document.documentElement.classList.contains('mb-sidebar-peek')) return;
    e.preventDefault();
    if (e.originalEvent?.repeat || $('.modal:visible, [aria-modal="true"]:visible').length) return;
    if (e.key === 'Enter') sendPromptFromInput(this);
    else clearChatInput($(this));
  });

  // Global kısayollar
  $(document).on('keydown', function(e) {
    if (e.isDefaultPrevented() || e.originalEvent?.isComposing) return;
    if (e.key === 'Enter' && e.originalEvent?.repeat && e.target.closest?.(
      '#send_stop_btn, .mb-sayfalama button, .mb-topbar-tool-btn, .message-action-btn, ' +
      '.feedback-modal-overlay button, .mb-arama-ac, [data-cc-popover], .cc-popover button, ' +
      '[data-oo-cekmece-ac], [data-oo-cekmece-kapat], .destek-tab-btn, [data-destek-git]'
    )) {
      e.preventDefault();
      return;
    }
    const key = (e.key || '').toLowerCase();
    if (key !== 'pageup' && key !== 'pagedown' && (e.originalEvent?.repeat || !(e.ctrlKey && e.altKey))) return;
    if ($('.modal:visible, [aria-modal="true"]:visible').length) return;

    if (e.ctrlKey && e.altKey && !e.shiftKey && !e.metaKey && key === 'n') {
      e.preventDefault();
      e.stopPropagation();

      const newChatButton = document.getElementById('new_chat_btn');
      if (newChatButton) {
        newChatButton.click();
      }
      return;
    }

    if (e.ctrlKey && e.altKey && !e.shiftKey && !e.metaKey && key === 'u') {
      e.preventDefault();
      e.stopPropagation();

      const fileInput = document.getElementById('file_upload');
      if (fileInput) {
        fileInput.click();
      }
      return;
    }

    if (e.key === 'PageUp' || e.key === 'PageDown') {
      e.preventDefault();
      e.stopPropagation();

      var chatContainer = $('.chat-container');

      if (chatContainer.length) {
        var sayfaKaydirmaMiktari = Math.max(160, Math.floor(chatContainer[0].clientHeight * 0.98));
        var hedefScrollTop = chatContainer.scrollTop() + (e.key === 'PageUp' ? -sayfaKaydirmaMiktari : sayfaKaydirmaMiktari);

        chatContainer.stop(true).animate({
          scrollTop: hedefScrollTop
        }, 200);
      }
      return;
    }

  });

  // Scroll olayını dinle (checkScrollPosition utils.js içinde tanımlı)
  function initScrollListener() {
    var container = document.querySelector('.chat-container');
    if (!container) {
      setTimeout(initScrollListener, 500);
      return;
    }
    
    container.addEventListener('scroll', function() {
      var distanceFromBottom = this.scrollHeight - this.scrollTop - this.clientHeight;
      var isNearBottom = distanceFromBottom < 20;
      
      window.isNearBottom = isNearBottom;
      
      if (isNearBottom) {
        $('#scroll_to_bottom_container').removeClass('show');
      } else {
        $('#scroll_to_bottom_container').addClass('show');
      }
    });
    
    var distanceFromBottom = container.scrollHeight - container.scrollTop - container.clientHeight;
    if (distanceFromBottom > 20) {
      $('#scroll_to_bottom_container').addClass('show');
    }
  }
  
  setTimeout(initScrollListener, 500);

  // Pasif dinleyiciler (DevTools uyarılarını engellemek için)
  const _chatEl = document.querySelector('.chat-container');
  if (_chatEl) {
    _chatEl.addEventListener('wheel', () => {}, { passive: true });
    _chatEl.addEventListener('touchstart', () => {}, { passive: true });
    _chatEl.addEventListener('touchmove', () => {}, { passive: true });
  }

  // Aşağı kaydırma butonu tıklaması
  $(document).on('click', '#scroll_to_bottom', function() { 
      if (typeof window.scrollToBottom === 'function') {
        window.scrollToBottom(true);
        setTimeout(function() {
          $('#scroll_to_bottom_container').removeClass('show');
        }, 100);
      }
  });
});