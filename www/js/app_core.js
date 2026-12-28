// www/js/app_core.js
// Bu dosya uygulamanın çekirdek mantığını, gözlemcileri ve bağlantı durumlarını yönetir.


// Medya tanılama logu: üretimde sessiz; localStorage.MERGEN_DEBUG_MEDIA = "1"
// ile açılır. Uyarı/hata logları (console.warn/error) her zaman açık kalır.
var mergenMediaDbg = window.__mergenMediaDbg = window.__mergenMediaDbg || function() {
  try {
    if (window.localStorage && localStorage.getItem('MERGEN_DEBUG_MEDIA') === '1' && window.console) {
      console.log.apply(console, arguments);
    }
  } catch (e) {}
};

let globalMessageObserver = null;

$(document).ready(function() {

  // Alt tarafa yakınlık bayrağını başlat
  window.isNearBottom = true;

  // CodeMirror örneklerini başlat
  if (window.initializeCodeMirrorInElement) {
    $('.code-container').each(function() {
      const wrapperId = $(this).closest('[id^="message_wrapper_"]').attr('id');
      if (wrapperId) {
        window.initializeCodeMirrorInElement(wrapperId);
      }
    });
  }

  // Global değişkenler
  let sessionTimeout;
  let warningShown = false;

  // Performans izleme
  const performanceMonitor = window.performanceMonitor || {
    start: function(action) {
      this[action + '_start'] = performance.now();
    },
    end: function(action) {
      const duration = performance.now() - this[action + '_start'];
      Shiny.setInputValue('performance_data', {
        action: action,
        duration: Math.round(duration)
      }, {
        priority: 'event'
      });
    }
  };

  // Shiny bağlandığında: son sekmeyi geri yükle ve geniş ekran ayarını uygula
	$(document).on('shiny:connected', function(event) {
	  setTimeout(() => {
		try {
		  const raw = localStorage.getItem('mergen_settings');
		  let widescreenEnabled = true;
		  if (raw) {
			const settings = JSON.parse(raw);
			if (typeof settings.enable_widescreen === 'boolean') {
			  widescreenEnabled = settings.enable_widescreen;
			}
		  }
		  if (typeof applyWidescreen === 'function') {
			applyWidescreen(widescreenEnabled);
		  }
		} catch (e) {
		  if (typeof applyWidescreen === 'function') {
			applyWidescreen(true);
		  }
		}
		
		if (window.updateCharCounter) window.updateCharCounter();
	  }, 200);
	});

  function getChatContentRoot() {
    return document.querySelector('#chat_content_container') ||
           document.querySelector('.chat-container');
  }

  function sonIstemiIsaretle(root) {
    if (!root || !root.children) return;
    let son = null;
    for (let i = root.children.length - 1; i >= 0; i--) {
      const c = root.children[i];
      if (c.classList && c.classList.contains('mergen-kullanici-istemi')) { son = c; break; }
    }
    const oncekiler = root.querySelectorAll('.mergen-son-istem');
    for (let i = 0; i < oncekiler.length; i++) if (oncekiler[i] !== son) oncekiler[i].classList.remove('mergen-son-istem');
    if (son && !son.classList.contains('mergen-son-istem')) son.classList.add('mergen-son-istem');
  }

  // Mesaj gözlemcisini güncel sohbet köküne bağla.
  let izlenenKok;
  const messageObserver = new MutationObserver(muts => {
    const root = izlenenKok;
    if (muts.some(m => m.target === root && [m.addedNodes, m.removedNodes].some(liste =>
      Array.prototype.some.call(liste || [], n => n.classList?.contains('mergen-kullanici-istemi'))))) {
      sonIstemiIsaretle(root);
    }
    let shouldScroll = false;
    muts.forEach(m => {
      m.addedNodes && m.addedNodes.forEach(node => {
        if (!(node instanceof HTMLElement)) return;

        if (node.id === 'typing-animation-wrapper') {
          // Yeni tasarımda "typing-animation-wrapper" yalnızca premium
          // akıl yürütme panelinin yerleşeceği kabuk olarak kullanılır;
          // klasik halka/snake animasyonu tamamen kaldırıldı.
          shouldScroll = true;
        } else if (node.classList.contains('message-bubble')) {
          const wrapper = node.closest('[id^="message_wrapper_"]');
          if (wrapper) updateMessageWrappersForWidescreen(wrapper);
          shouldScroll = true;
        }
      });
    });
    if (shouldScroll) setTimeout(() => scrollToBottom(true), 10);
  });

  function attachMessageObserver(isReconnection = false) {
    const root = getChatContentRoot();
    if (!root) {
      console.warn('[MERGEN] message observer: root not found');
      return;
    }

    if (globalMessageObserver) {
      globalMessageObserver.disconnect();
    }

    sonIstemiIsaretle(root);
    izlenenKok = root;
    globalMessageObserver = messageObserver;
    globalMessageObserver.observe(root, {
      childList: true,
      subtree: true
    });

    if (isReconnection) {
      mergenMediaDbg('[MERGEN] message observer reinitialized after reconnection');
    }
  }

  // CodeMirror observer fonksiyonunu tanımla (tekrar kullanılabilir)
  // NOT: Önceden iki ayrı yerde aynı kod vardı, şimdi tek fonksiyona çıkarıldı
  let codeMirrorObserver = null;

  function attachCMObserver(isReconnection = false) {
    const root = getChatContentRoot();
    if (!root) {
      console.warn('[MERGEN] CM observer: root not found');
      return;
    }
    const initFor = (ta) => {
      const wrapper = ta.closest('[id^="message_wrapper_"]');
      if (wrapper && window.initializeCodeMirrorInElement) {
        window.initializeCodeMirrorInElement(wrapper.id);
      }
    };

    if (codeMirrorObserver) {
      codeMirrorObserver.disconnect();
    }

    codeMirrorObserver = new MutationObserver(muts => {
      muts.forEach(m => {
        m.addedNodes && m.addedNodes.forEach(node => {
          if (!(node instanceof HTMLElement)) return;
          if (node.matches && node.matches('.codemirror-textarea')) initFor(node);
          node.querySelectorAll && node.querySelectorAll('.codemirror-textarea').forEach(initFor);
        });
      });
    });
    codeMirrorObserver.observe(root, {
      childList: true,
      subtree: true
    });
    if (isReconnection) {
      mergenMediaDbg('[MERGEN] CodeMirror observer reinitialized after reconnection');
    }
  }
 
  // .codemirror-textarea eklendiğinde CM'yi otomatik başlat
  attachMessageObserver(false);
  attachCMObserver(false);
 
  // Bağlantı kesildiğinde temizlik yap
  $(document).on('shiny:disconnected', function(event) {
    if (globalMessageObserver) {
      globalMessageObserver.disconnect();
      globalMessageObserver = izlenenKok = null;
    }
    if (codeMirrorObserver) {
      codeMirrorObserver.disconnect();
      codeMirrorObserver = null;
    }
    if (window.pendingTimeouts) {
      window.pendingTimeouts.forEach(clearTimeout);
    }
    $('.disconnect-overlay').appendTo(document.body).css('display', 'flex');
  });
 
  // Shiny yeniden bağlandığında tekrar başlat
  $(document).on('shiny:connected', function(event) {
    $('.disconnect-overlay').hide();
    attachMessageObserver(true);
    attachCMObserver(true);
  });

  // Diğer fonksiyonlar
  function getCapabilityChatInput() {
    if (typeof window.getMergenChatInputElement === 'function') {
      return window.getMergenChatInputElement();
    }
    return document.querySelector(
      window.MERGEN_CHAT_INPUT_SELECTOR || '#user_input, .chat-input, textarea[name="user_input"]'
    );
  }

  function submitCapabilityMessage(message) {
    const inputEl = getCapabilityChatInput();
    if (!inputEl) return;

    inputEl.value = message;
    inputEl.dispatchEvent(new Event('input', { bubbles: true }));

    const sendBtn = document.getElementById('send_stop_btn');
    if (sendBtn) {
      sendBtn.click();
    }
  }

	window.sendCapabilityMessage = function(message, model) {
	  if (model) {
		mergenMediaDbg('Setting model to:', model);

		// Use Shiny.setInputValue if available, otherwise set input directly
		if (typeof Shiny !== 'undefined' && Shiny.setInputValue) {
		  Shiny.setInputValue('quick_action_model_change', model, {
			priority: 'event'	
		  });

		  setTimeout(function() {
        submitCapabilityMessage(message);
		  }, 200);
		} else {
		  console.warn('Shiny is not available yet');
		}
	  } else {
      submitCapabilityMessage(message);
	  }
	};
  
  // Alt tarafa yakınlık bayrağını global yap
  window.isNearBottom = isNearBottom;
});