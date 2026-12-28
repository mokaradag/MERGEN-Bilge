/* www/js/tts_visualizer.js */
/**
 * Dosya Yolu: www/js/tts_visualizer.js
 * Açıklama: Persona konuşma hapı. TTS veya AI Uzman konuşurken etkin sayfa
 * başlığındaki hapta beş ince ses çubuğu oynar (yalnız CSS; canvas ve sürekli
 * çizim döngüsü yok) ve durdurma düğmesi görünür. Diğer modüller
 * window.ttsVisualizerState (setTalking/setIdle/setPaused/stop) ile çağırır.
 */

$(document).ready(function() {
  'use strict';

  var konusmaZamanlayici = null;

  function kapsayici() {
    return document.querySelector('.tts-visualizer-container');
  }

  // Aktif sekmedeki görünür başlığı bulur; hap bu başlığa taşınır.
  function getActiveHeader() {
    var selectors = [
      '.tab-pane.active .oo-oda-acik .oo-page-header',
      '.tab-pane.active .admin-arac-cubugu:visible',
      '.tab-pane.active .chat-header:visible',
      '.tab-pane.active .mb-liste-araclar:visible',
      '.tab-pane.active .settings-header-fixed:visible',
      '.tab-pane.active .destek-page:visible',
      '.content-wrapper .chat-header:visible',
      '.content-wrapper .settings-header-fixed:visible'
    ];
    for (var i = 0; i < selectors.length; i++) {
      var $header = $(selectors[i]).first();
      if ($header.length) return $header;
    }
    return $();
  }

  function listeYapiskanGuncelle(el, aktif) {
    document.querySelectorAll('.mb-liste-araclar.mb-tts-aktif').forEach(function(bar) {
      bar.classList.remove('mb-tts-aktif');
    });
    var araclar = el && aktif && el.closest ? el.closest('.mb-liste-araclar') : null;
    if (araclar) araclar.classList.add('mb-tts-aktif');
  }

  function mountVisualizerInHeader() {
    var $wrapper = $('#tts_visualizer_floating');
    if (!$wrapper.length) return;
    var $header = getActiveHeader();
    if (!$header.length || $wrapper.parent().is($header)) {
      var elMevcut = kapsayici();
      if (elMevcut) listeYapiskanGuncelle(elMevcut, elMevcut.classList.contains('talking-mode') || elMevcut.classList.contains('paused-mode'));
      return;
    }
    if ($header.hasClass('destek-page')) {
      $header.prepend($wrapper);
      return;
    }
    var $visibleChildren = $header.children(':visible');
    // Başlıkta sol grup ile sağ grup arasına yerleştir.
    if ($visibleChildren.length >= 2) {
      $wrapper.insertAfter($visibleChildren.eq(0));
    } else {
      $header.append($wrapper);
    }
    var elYeni = kapsayici();
    if (elYeni) listeYapiskanGuncelle(elYeni, elYeni.classList.contains('talking-mode') || elYeni.classList.contains('paused-mode'));
  }

  function konusuyor(acik, duraklatildi) {
    clearTimeout(konusmaZamanlayici);
    konusmaZamanlayici = null;
    var el = kapsayici();
    if (!el) return;
    if (!acik && !duraklatildi && el.contains(document.activeElement)) {
      var acikOda = el.closest && el.closest('.oo-oda-acik');
      var hedef = acikOda && ['.oo-composer-girdi', '.oo-btn-kapat', '.oo-oda-baslik-metin']
        .map(secici => acikOda.querySelector(secici))
        .find(aday => aday && !aday.disabled && aday.getClientRects().length && getComputedStyle(aday).visibility === 'visible');
      if (hedef) {
        if (hedef.tabIndex < 0 && hedef.matches('.oo-oda-baslik-metin')) hedef.tabIndex = -1;
        hedef.focus();
      } else {
        el.tabIndex = -1;
        el.focus();
      }
    }
    el.classList.toggle('talking-mode', !!acik);
    el.classList.toggle('paused-mode', !!duraklatildi);
    listeYapiskanGuncelle(el, !!(acik || duraklatildi));
  }

  // Ad, baş harf ve avatar sunucudan gelir; görsel yüklenemezse baş harf kalır.
  function kimlikGuncelle(mesaj) {
    var el = kapsayici();
    if (!el || !mesaj) return;
    var ad = el.querySelector('.tts-name-text');
    var harf = el.querySelector('.tts-avatar-harf');
    var avatar = el.querySelector('.tts-avatar');
    var img = el.querySelector('.tts-avatar-img');
    if (ad && typeof mesaj.name === 'string') ad.textContent = mesaj.name;
    if (harf && typeof mesaj.initial === 'string') harf.textContent = mesaj.initial;
    if (img && avatar && typeof mesaj.avatar === 'string' && mesaj.avatar &&
        img.getAttribute('src') !== mesaj.avatar) {
      avatar.classList.add('tts-avatar-yok');
      img.onload = function() { avatar.classList.remove('tts-avatar-yok'); };
      img.onerror = function() { avatar.classList.add('tts-avatar-yok'); };
      img.setAttribute('src', mesaj.avatar);
    }
  }

  // R veya diğer JS dosyalarından erişilebilecek küresel durum nesnesi
  window.ttsVisualizerState = {
    setTalking: function() { konusuyor(true); },
    setIdle: function() { konusuyor(false); },
    // Ses geçici olarak durduğunda çubuklar da durur.
    setPaused: function() { konusuyor(false, true); },

    // Seslendirmeyi tamamen durdur (kullanıcı durdur düğmesine bastığında)
    stop: function() {
      this.setIdle();

      if (window.mergenTTS && typeof window.mergenTTS.stop === 'function') {
        window.mergenTTS.stop();
      }

      if (window.AIExpertManager && window.AIExpertManager.state.isSpeaking) {
        window.AIExpertManager.stopSubtitle({});
      }

      // Yalnızca TTS/AI Uzman seslerini durdur; arka plan müziğine dokunma
      $('.tts-audio-wrapper audio, audio[data-mergen-audio-owner="tts"], audio[data-mergen-audio-owner="ai_expert"]').each(function() {
        try {
          this.pause();
          this.currentTime = 0;
        } catch (e) {}
      });
    }
  };

  $(document).on('click', '.tts-visualizer-container .tts-dur', function() {
    window.ttsVisualizerState.stop();
  });

  // --- Shiny Mesaj İşleyicileri ---
  // Hap etkin sayfa başlığına yerleşir (görünürlük açıldığında).
  Shiny.addCustomMessageHandler('mountTTSVisualizer', function(_mesaj) {
    mountVisualizerInHeader();
  });

  // Konuşma durumu ve persona kimliği R'dan gelir.
  Shiny.addCustomMessageHandler('updateTTSVisualizer', function(message) {
    mountVisualizerInHeader();
    if (!kapsayici() || !message) return;
    kimlikGuncelle(message);
    if (!message.state) return;

    if (message.state === 'talking') {
      konusuyor(true);
      // Süre bilgisi varsa konuşma bitince çubuklar kendiliğinden durur.
      if (message.duration > 0) {
        konusmaZamanlayici = setTimeout(function() {
          konusuyor(false);
        }, (message.duration * 1000) + 500);
      }
    } else {
      konusuyor(false);
    }
  });

  // Sekme değişince hap yeni sayfanın başlığına taşınır.
  $(document).on('shown.bs.tab', function() {
    setTimeout(mountVisualizerInHeader, 100);
  });

  $(window).on('resize', function() {
    setTimeout(mountVisualizerInHeader, 50);
  });

  function isVisualizerAudio(audio) {
    if (!audio || audio.tagName !== 'AUDIO') return false;
    var owner = audio.dataset ? audio.dataset.mergenAudioOwner : '';
    if (owner === 'tts' || owner === 'ai_expert' || owner === 'tts_manual') {
      return true;
    }
    return $(audio).closest('.tts-audio-wrapper').length > 0;
  }

  // --- Ses Olayı Dinleyicileri (Yedek) ---
  // Sayfadaki TTS/AI Uzman sesi oynatıldığında hap konuşma durumuna geçer.
  document.addEventListener('play', function(e) {
    if (isVisualizerAudio(e.target)) {
      window.ttsVisualizerState.setTalking();
    }
  }, true);

  document.addEventListener('pause', function(e) {
    if (window.mergenTTS && window.mergenTTS.currentAudio === e.target) return;
    if (isVisualizerAudio(e.target)) window.ttsVisualizerState.setIdle();
  }, true);

  document.addEventListener('ended', function(e) {
    if (isVisualizerAudio(e.target)) window.ttsVisualizerState.setIdle();
  }, true);

  mountVisualizerInHeader();
  setTimeout(mountVisualizerInHeader, 250);
});
