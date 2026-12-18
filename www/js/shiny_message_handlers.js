// www/js/shiny_message_handlers.js
// Shiny sunucusundan gelen özel mesajları işleyen handler'lar

$(document).ready(function() {

  let canliBolge = null;
  // Ekran okuyucu bildirimi: meşgul balonun dışında, tek bir kibar canlı bölge.
  // Bölge modül yüklenirken (boş) oluşturulur; aynı görevde oluşturulup
  // doldurulan bir canlı bölgenin ilk duyurusu bazı ekran okuyucularda kaçar.
  if (document.body && typeof document.createElement === 'function') {
    canliBolge = document.createElement('div');
    canliBolge.setAttribute('role', 'status');
    canliBolge.setAttribute('aria-live', 'polite');
    canliBolge.className = 'mergen-istem-canli-bolge';
    canliBolge.style.cssText = 'position:absolute;top:0;left:0;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap;';
    document.body.appendChild(canliBolge);
  }

  // Balonsuz görünümde yalnız hiç düzenlenmemiş son sesli ek çıkarılabilir.
  let sesEki = null;
  document.addEventListener?.('input', e => {
    if (sesEki && e.target === window.getMergenChatInputElement?.()) sesEki = null;
  });
  function taslagiGuncelle(alan, deger, fark) {
    const { selectionStart: bas, selectionEnd: son, selectionDirection: yon } = alan;
    alan.value = deger;
    if (Number.isInteger(bas) && Number.isInteger(son) && typeof alan.setSelectionRange === 'function') {
      try { alan.setSelectionRange(Math.max(0, bas + fark), Math.max(0, son + fark), yon); } catch (e) {}
    }
    window.adjustTextareaHeight?.(alan);
    window.updateCharCounter?.();
  }

  // Tek sonuç kanalı, balon modülü yokken de sesli retleri karşılar.
  Shiny.addCustomMessageHandler('mergenIstemSonucu', function(veri) {
    const balon = window.MergenBekleyenIstem;
    const sesli = typeof veri?.sesli_metin === 'string';
    const ham = sesli ? veri.sesli_metin : veri?.text;
    if (veri?.ses_id || typeof ham === 'string') {
      if (veri.sahip_nesli !== (window.mergenIstemSahipNesli || 0)) return;
    }
    if (veri?.durum !== 'ret' || typeof ham !== 'string') {
      if (balon) balon.sonucuIsle(veri);
      else if (veri?.durum === 'kabul' && sesEki && veri.ses_id === sesEki.id) {
        const { deger, uzunluk } = sesEki;
        const alan = window.getMergenChatInputElement?.();
        sesEki = null;
        if (alan && alan.value === deger) taslagiGuncelle(alan, deger.slice(uzunluk), -uzunluk);
      }
      return;
    }
    const metin = ham.replace(/\r\n?/g, '\n');
    const ekVar = !!document.querySelector('#file_prompt_indicator_ui')?.children?.length;
    const uyari = ekVar ? ' Göndermeden önce dosya seçimini kontrol edin.' : '';
    if (!metin.trim()) {
      if (!sesli && canliBolge) canliBolge.textContent = 'Dosya istemi gönderilmedi.' +
        (uyari || ' Lütfen dosyayı yeniden ekleyin.');
      return;
    }
    if (balon) {
      if (!balon.sonucuIsle(sesli ? { ...veri, sesli_metin: metin } : { ...veri, text: metin })) return;
    } else {
      const alan = window.getMergenChatInputElement?.();
      if (!alan) return;
      const tekrar = sesEki && veri.ses_id === sesEki.id && alan.value === sesEki.deger;
      if (!tekrar && (alan.value !== metin || (sesEki && veri.ses_id && veri.ses_id !== sesEki.id))) {
        const ek = metin + (alan.value ? '\n' : '');
        taslagiGuncelle(alan, ek + alan.value, ek.length);
        sesEki = veri.ses_id ? { id: veri.ses_id, deger: alan.value, uzunluk: ek.length } : null;
      }
    }
    if (canliBolge) canliBolge.textContent = (sesli ? 'Sesli istem' : 'İstem') +
      ' gönderilmedi. Metin giriş alanında.' + uyari +
      (balon?.varMi() ? ' Diğer istem gönderiliyor…' : '');
  });

  // Giriş alanı isteğe bağlı balon modülü yüklenmediğinde de sahip değişimini izler.
  function eskiTaslakGecmisiniEngelle(e) {
    if ((e.inputType === 'historyUndo' || e.inputType === 'historyRedo') &&
        e.target === window.getMergenChatInputElement()) e.preventDefault();
  }

  Shiny.addCustomMessageHandler('mergenBekleyenIstemSifirla', function(veri) {
    sesEki = null;
    const nesil = veri && veri.nesil;
    if (Number.isSafeInteger(nesil)) {
      window.mergenIstemSahipNesli = Math.max(window.mergenIstemSahipNesli || 0, nesil);
    }
    if (window.MergenBekleyenIstem) {
      window.MergenBekleyenIstem.sahipDegisti(veri);
    } else if ((!veri || veri.neden !== 'yetki_degisti') && window.getMergenChatInputElement) {
      if (canliBolge) canliBolge.textContent = '';
      const input = window.getMergenChatInputElement();
      if (input) {
        input.value = '';
        if (window.adjustTextareaHeight) window.adjustTextareaHeight(input);
        if (window.updateCharCounter) window.updateCharCounter();
      }
      document.addEventListener('beforeinput', eskiTaslakGecmisiniEngelle, true);
    }
  });

  function normalizeMessagePayload(value) {
    if (window.MergenEncoding &&
        typeof window.MergenEncoding.normalizePayload === 'function') {
      return window.MergenEncoding.normalizePayload(value);
    }
    return value;
  }

  function normalizeMessageText(value) {
    if (window.MergenEncoding &&
        typeof window.MergenEncoding.normalizeText === 'function') {
      return window.MergenEncoding.normalizeText(value == null ? '' : String(value));
    }
    return value == null ? '' : String(value);
  }

  function updateNamedTimestamp(data) {
    if (!data || !data.time) return;

    var targetId = data.id || 'last_update_time';
    var el = document.getElementById(targetId);

    if (!el && targetId !== 'last_update_time') {
      el = document.getElementById('last_update_time');
    }

    if (!el) {
      var candidates = document.querySelectorAll("span[id$='last_update_time']");
      if (candidates.length > 0) {
        el = candidates[0];
      }
    }

    if (el) {
      el.textContent = 'Son Güncelleme: ' + normalizeMessageText(data.time);
    }
  }

  // Sistem Durumu ve Yönetici Paneli zaman damgaları tek merkezden güncellenir.
  Shiny.addCustomMessageHandler('updateHealthTimestamp', updateNamedTimestamp);
  Shiny.addCustomMessageHandler('updateAdminTimestamp', updateNamedTimestamp);

  Shiny.addCustomMessageHandler('showToast', function(data) {
    if (typeof window.showToast === 'function') {
      window.showToast(normalizeMessageText(data.message), data.type || 'info', data.duration);
    }
  });

  Shiny.addCustomMessageHandler('scrollToBottom', function(data) {
    if (typeof window.scrollToBottom === 'function') {
      window.scrollToBottom(data.smooth !== false);
    }
  });

  Shiny.addCustomMessageHandler('smartScrollToBottom', function(data) {
    if (typeof window.smartScrollToBottom === 'function') {
      window.smartScrollToBottom();
    }
  });

  Shiny.addCustomMessageHandler('initializeCodeMirror', function(data) {
    setTimeout(function() {
      if (typeof window.initializeCodeMirror === 'function') {
        window.initializeCodeMirror();
      }
    }, 100);
  });

  Shiny.addCustomMessageHandler('initializeCodeMirrorInElement', function(data) {
    if (data && data.elementId && typeof window.initializeCodeMirrorInElement === 'function') {
      setTimeout(function() {
        window.initializeCodeMirrorInElement(data.elementId);
      }, 100);
    }
  });

  Shiny.addCustomMessageHandler('updateFontSize', function(data) {
    const container = document.querySelector('.chat-container');
    if (!container) return;
    
    container.classList.remove('font-small', 'font-medium', 'font-large', 'font-xlarge');
    
    if (data.size === 'small') {
      container.classList.add('font-small');
    } else if (data.size === 'large') {
      container.classList.add('font-large');
    } else if (data.size === 'xlarge') {
      container.classList.add('font-xlarge');
    } else {
      container.classList.add('font-medium');
    }
    
    setTimeout(function() {
      if (typeof window.smartScrollToBottom === 'function') {
        window.smartScrollToBottom();
      }
    }, 100);
  });

  Shiny.addCustomMessageHandler('toggleAllTimestamps', function(data) {
    const timestamps = document.querySelectorAll('.message-time');
    const enabled = data.enabled === true;
    
    timestamps.forEach(function(ts) {
      if (enabled) {
        ts.classList.remove('hidden');
        ts.style.display = '';
      } else {
        ts.classList.add('hidden');
        ts.style.display = 'none';
      }
    });
  });

  Shiny.addCustomMessageHandler('toggleWidescreen', function(data) {
    const container = document.querySelector('.chat-container');
    if (!container) return;
    
    if (data.enabled === true) {
      container.classList.add('widescreen-mode');
    } else {
      container.classList.remove('widescreen-mode');
    }
  });

  // NOT: initStreamingMessage, streamingUpdate ve finalizeStreamingMessage
  // işleyicileri streaming_manager.js tarafından yönetilir.
  // Shiny her mesaj tipi için yalnızca bir işleyici desteklediğinden burada tekrar tanımlamıyoruz.

	Shiny.addCustomMessageHandler('updateFollowupSuggestions', function(data) {
	  if (!data || !data.id || !data.followups) return;

	  var followups = Array.isArray(data.followups)
		? data.followups
		: [data.followups];

	  followups = followups
		.map(function(q) {
		  return normalizeMessageText(q).trim();
		})
		.filter(function(q) {
		  return q.length > 0;
		});

	  if (!followups.length) return;

	  var containerId = 'followup_container_' + data.id;
	  var container = document.getElementById(containerId);

	  // True streaming path: initial AI bubble is created before followups exist,
	  // so the followup container may not have been rendered by R.
	  if (!container) {
		var wrapper = document.getElementById('message_wrapper_' + data.id);
		if (!wrapper) return;

		var aiMessage = wrapper.querySelector('.ai-message');
		if (!aiMessage) return;

		container = document.createElement('div');
		container.id = containerId;
		container.className = 'followup-suggestions-box';
		container.setAttribute('data-has-items', 'true');

		aiMessage.appendChild(container);
	  }

	  container.innerHTML = '';
	  container.setAttribute('data-has-items', 'true');

	  if (data.pending) {
		container.classList.add('pending');
	  } else {
		container.classList.remove('pending');
	  }

	  // Baslik cagiran tarafindan degistirilebilir: ayni kanal netlestirme
	  // secenekleri icin de kullaniliyor ve onlar takip sorusu degildir.
	  // Metin `textContent` ile yazilir; sunucudan gelen baslik HTML olamaz.
	  var titleDiv = document.createElement('div');
	  titleDiv.className = 'followup-suggestions-title';
	  var titleIcon = document.createElement('i');
	  titleIcon.className = 'fas fa-lightbulb';
	  var titleText = document.createElement('span');
	  titleText.textContent = normalizeMessageText(data.title || '').trim() ||
		'Önerilen Takip Soruları';
	  titleDiv.appendChild(titleIcon);
	  titleDiv.appendChild(titleText);
	  container.appendChild(titleDiv);

	  var listDiv = document.createElement('div');
	  listDiv.className = 'followup-suggestions-list';

	  followups.forEach(function(question) {
		var btn = document.createElement('button');
		btn.type = 'button';
		btn.className = 'followup-option';
		btn.setAttribute('data-question', question);

		var textSpan = document.createElement('span');
		textSpan.textContent = question;
		btn.appendChild(textSpan);

		var icon = document.createElement('i');
		icon.className = 'fas fa-arrow-up-right-from-square';
		btn.appendChild(icon);

		listDiv.appendChild(btn);
	  });

	  container.appendChild(listDiv);

	  if (typeof window.smartScrollToBottom === 'function') {
		setTimeout(function() {
		  window.smartScrollToBottom();
		}, 50);
	  }
	});

  // NOT: playAudioMessage işleyicisi tts_manager.js'deki kuyruk sistemi tarafından yönetilir.
  // Burada tekrar tanımlamıyoruz, çünkü Shiny her mesaj tipi için yalnızca bir işleyici destekler.

  Shiny.addCustomMessageHandler('showNeuralAnimation', function(message) {
    if (typeof window.startNeuralWelcomeAnimation === 'function') {
      window.startNeuralWelcomeAnimation(message || {});
      return;
    }
    setTimeout(function() {
      if (window.NeuralWelcomeAnimation && typeof window.NeuralWelcomeAnimation.init === 'function') {
        window.NeuralWelcomeAnimation.init();
      }
    }, 120);
  });

  // NOT: Müzik işleyicileri (initMusicManager, toggleMusic, setMusicPlaylist, setMusicCharacter, setMusicVolume)
  // music_manager.js tarafından yönetilir. Burada tekrar tanımlamıyoruz.

  // Tarayıcı sohbet kaydı sunucunun doğruladığı sahip etiketine bağlıdır
  // ({v, owner, messages}). Etiketi yalnızca sunucu üretir ve geri yüklemede
  // yalnızca sunucu karşılaştırır; sahipsiz/eski biçim kayıt hiç gönderilmez.
  var CHAT_STORAGE_KEY = 'mergen_current_chat';

  Shiny.addCustomMessageHandler('saveCurrentChat', function(payload) {
    try {
      payload = normalizeMessagePayload(payload) || {};
      var owner = typeof payload.owner === 'string' ? payload.owner : '';
      var messages = Array.isArray(payload.messages) ? payload.messages : [];
      if (!owner || window.__mergenBrowserAuthCleared) return;
      // Kayda sığan mesaj kalmadıysa eski kayıt bırakılmaz (sonraki yüklemede
      // bayat sohbet geri gelirdi).
      if (messages.length === 0) {
        localStorage.removeItem(CHAT_STORAGE_KEY);
        return;
      }
      localStorage.setItem(CHAT_STORAGE_KEY, JSON.stringify({ v: 2, owner: owner, messages: messages }));
    } catch (e) {
      console.warn('Chat kaydedilemedi:', e);
    }
  });

  Shiny.addCustomMessageHandler('clearCurrentChat', function(data) {
    try {
      localStorage.removeItem(CHAT_STORAGE_KEY);
    } catch (e) {}
  });

  Shiny.addCustomMessageHandler('highlightSearchMatch', function(data) {
    if (!data || !data.messageId) return;
    
    const wrapper = document.getElementById('message_wrapper_' + data.messageId);
    if (!wrapper) return;
    
    wrapper.scrollIntoView({ behavior: 'smooth', block: 'center' });
    
    wrapper.classList.add('search-match-highlight');
    
    setTimeout(function() {
      wrapper.classList.remove('search-match-highlight');
    }, 3000);
  });

  Shiny.addCustomMessageHandler('clearSearchHighlights', function(data) {
    const highlighted = document.querySelectorAll('.search-match-highlight');
    highlighted.forEach(function(el) {
      el.classList.remove('search-match-highlight');
    });
  });

  // Sayfa kapanışında DOM'dan sohbet kazınmaz: balon metni başlık/saat/düğme
  // yazılarını içerir ve sunucunun her mesaj değişiminde gönderdiği kanonik
  // kaydı (saveCurrentChat) bozardı. Tarayıcı kaydının tek yazıcısı sunucudur.

  setTimeout(function() {
    try {
      const savedChat = localStorage.getItem('mergen_current_chat');
      if (savedChat) {
        const kayit = normalizeMessagePayload(JSON.parse(savedChat));
        const gecerli = kayit && !Array.isArray(kayit) && kayit.v === 2 &&
          typeof kayit.owner === 'string' && kayit.owner &&
          Array.isArray(kayit.messages) && kayit.messages.length > 0;
        if (!gecerli) {
          // Sahibe bağlı olmayan (eski biçim) kayıt geri yüklenmez.
          localStorage.removeItem(CHAT_STORAGE_KEY);
        } else {
          Shiny.setInputValue('load_chat_from_storage', { owner: kayit.owner, messages: kayit.messages }, { priority: 'event' });
        }
      }
    } catch (e) {
      console.warn('Chat yüklenemedi:', e);
    }
  }, 1000);

  Shiny.addCustomMessageHandler('removeExcelFromContext', function(msg) {
    msg = normalizeMessagePayload(msg || {});
    var filenames = (msg.filenames || []).map(normalizeMessageText);

    filenames.forEach(function(fname) {
      var checkboxes = Array.prototype.filter.call(
        document.querySelectorAll('input.attach-checkbox[data-filename]'),
        function(cb) {
          return normalizeMessageText(cb.getAttribute('data-filename')) === fname;
        }
      );

      checkboxes.forEach(function(cb) {
        if (cb.checked) {
          cb.checked = false;
          var fid = cb.getAttribute('data-file-id');
          Shiny.setInputValue('file_manager_module-attach_toggled', {
            id: fid,
            filename: fname,
            checked: false,
            nonce: Math.random()
          }, {priority: 'event'});
        }
      });
    });
  });

  // Hızlı eylem butonları için güvenli işleyici (inline JS söz dizimi hatasını önler)
  // Aynı butona hızlı çift tıklama Shiny tarafında yinelenen hızlı işlem olayı üretmemelidir.
  var QUICK_ACTION_DEBOUNCE_MS = 600;
  var lastQuickActionSignature = '';
  var lastQuickActionAt = 0;

  function resetQuickActionButton(btn) {
    if (!btn) return;
    btn.disabled = false;
    btn.removeAttribute('aria-disabled');
  }

  window._handleQuickAction = function(btn) {
    if (!btn) return false;

    if (btn.disabled || btn.getAttribute('aria-disabled') === 'true') {
      $('.custom-tooltip').remove();
      return false;
    }

    if (typeof Shiny === 'undefined' ||
        typeof Shiny.setInputValue !== 'function') {
      console.warn('[QUICK_ACTION] Shiny bağlantısı hazır değil; hızlı işlem gönderilmedi.');
      $('.custom-tooltip').remove();
      return false;
    }

    var model = btn.getAttribute('data-action-model') || '';
    var actionId = btn.getAttribute('data-action-id') || '';

    if (!actionId) {
      return false;
    }

    var now = Date.now ? Date.now() : new Date().getTime();
    var signature = actionId + '|' + model;

    if (lastQuickActionSignature === signature &&
        (now - lastQuickActionAt) < QUICK_ACTION_DEBOUNCE_MS) {
      $('.custom-tooltip').remove();
      return false;
    }

    lastQuickActionSignature = signature;
    lastQuickActionAt = now;

    btn.disabled = true;
    btn.setAttribute('aria-disabled', 'true');

    Shiny.setInputValue('quick_template', {
      text: '',
      model: model,
      action_id: actionId
    }, {priority: 'event'});

    window.setTimeout(function() {
      resetQuickActionButton(btn);
    }, QUICK_ACTION_DEBOUNCE_MS);

    $('.custom-tooltip').remove();
    $('#welcome_fullscreen_container').fadeOut(300);

    return false;
  };

});