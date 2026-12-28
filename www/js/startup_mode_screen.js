// www/js/startup_mode_screen.js
// Dosya Yolu: www/js/startup_mode_screen.js
// Açıklama: Zengin Deneyim açılışındaki deneyim modu ekranı ("Nasıl çalışmak
//   istersiniz?"). Ekran yalnız ilk Zengin Deneyim açılışında gösterilir;
//   karar R/module_startup_lane.R köprüsünden window.MergenModEkrani ile
//   verilir. "Başla" seçimi selected_experience_mode
//   olarak sunucuya bildirir (R/module_startup_screen.R). Görünüm (Koyu/Açık)
//   seçimi uygulamanın temasını MergenTheme ile hemen değiştirir. Ayarlar >
//   Persona mod seçeneklerinin eşitlenmesi (updateSettingsMode) de buradadır.

(function () {
  'use strict';

  var AYAR_ANAHTARI = 'mergen_settings';
  var MODLAR = ['odak', 'denge', 'kesif'];
  var VARSAYILAN_MOD = 'denge';
  var KAPI_SINIFI = 'mergen-boot-shell-gate';

  var sonIstek = 0;
  var durum = { mod: null, persona: null, acik: false, bekliyor: false, bitti: false };

  function ekran() {
    return document.getElementById('mb-mod-ekrani');
  }

  function ayarlariOku() {
    try {
      var ham = window.localStorage.getItem(AYAR_ANAHTARI);
      var veri = ham ? JSON.parse(ham) : null;
      return (veri && typeof veri === 'object' && !Array.isArray(veri)) ? veri : {};
    } catch (e) {
      return {};
    }
  }

  function ozellikHaritasi(el) {
    try {
      return JSON.parse(el.getAttribute('data-ozellikler') || '{}');
    } catch (e) {
      return {};
    }
  }

  function dugmeler(el, secici) {
    return Array.prototype.slice.call(el.querySelectorAll(secici));
  }

  // Radyo grubunda seçili düğmeyi, aria-checked ve sekme sırasını eşitler.
  function radyoIsaretle(liste, nitelik, deger) {
    liste.forEach(function (d) {
      var secili = d.getAttribute(nitelik) === deger;
      d.classList.toggle('mb-secili', secili);
      d.setAttribute('aria-checked', secili ? 'true' : 'false');
      d.tabIndex = secili ? 0 : -1;
    });
  }

  function secimDegisti(el) {
    if (!durum.gonderilen) return;
    durum.gonderilen = null;
    el.querySelector('.mb-mod-gec').hidden = true;
    el.querySelector('.mb-mod-not').textContent = "Ayarlar'dan dilediğinizde değiştirebilirsiniz.";
  }

  function modSec(el, mod) {
    if (MODLAR.indexOf(mod) === -1) return;
    if (durum.mod !== mod) secimDegisti(el);
    durum.mod = mod;
    radyoIsaretle(dugmeler(el, '.mb-mod-secenek'), 'data-mode', mod);
    el.setAttribute('data-secili-mod', mod);

    // Önizleme: seçili modun açtığı özellikler görünür olur.
    var acik = ozellikHaritasi(el)[mod] || [];
    dugmeler(el, '[data-ozellik]').forEach(function (o) {
      o.classList.toggle('mb-acik', acik.indexOf(o.getAttribute('data-ozellik')) !== -1);
    });

    // Persona satırı yalnız Bütünleşik modda etkileşimlidir.
    var kap = el.querySelector('.mb-mod-persona-kap');
    if (kap) {
      var etkin = mod === 'kesif';
      kap.classList.toggle('mb-acik', etkin);
      if (etkin) {
        kap.removeAttribute('inert');
        kap.removeAttribute('aria-hidden');
      } else {
        kap.setAttribute('inert', '');
        kap.setAttribute('aria-hidden', 'true');
      }
    }
  }

  function personaSec(el, kimlik) {
    var liste = dugmeler(el, '.mb-mod-persona');
    if (liste.length === 0) return;
    var hedef = liste.filter(function (d) { return d.getAttribute('data-character') === kimlik; })[0] || liste[0];
    var yeniPersona = hedef.getAttribute('data-character');
    if (durum.persona !== yeniPersona) secimDegisti(el);
    durum.persona = yeniPersona;
    radyoIsaretle(liste, 'data-character', durum.persona);

    var tamAd = hedef.getAttribute('data-ad') || '';
    var aciklama = hedef.getAttribute('data-aciklama') || '';
    var bilgiAd = el.querySelector('.mb-mod-persona-bilgi-ad');
    var bilgiMetin = el.querySelector('.mb-mod-persona-bilgi-metin');
    if (bilgiAd) bilgiAd.textContent = tamAd;
    if (bilgiMetin) bilgiMetin.textContent = aciklama ? ' · ' + aciklama : '';

    // Önizlemedeki avatar ve uzman etiketi seçili personayı izler (ilk ad).
    var ad = tamAd.split(' ')[0];
    var avatar = el.querySelector('.mb-mod-onizleme-avatar-harf');
    if (avatar) avatar.textContent = ad.charAt(0).toLocaleUpperCase('tr-TR');
    var uzman = el.querySelector('.mb-mod-onizleme-uzman-ad');
    if (uzman) uzman.textContent = 'UZMAN · ' + ad.toLocaleUpperCase('tr-TR');
  }

  // Görünüm seçimi gerçek temayı uygular; sahne iki temada da laciverttir,
  // bu yüzden yalnız önizleme değişir.
  function temaIsaretle(el, tema) {
    radyoIsaretle(dugmeler(el, '.mb-mod-tema'), 'data-tema', tema);
  }

  function temaSec(el, tema) {
    if (tema !== 'dark' && tema !== 'light') return;
    if (window.MergenTheme && typeof window.MergenTheme.set === 'function') {
      tema = window.MergenTheme.set(tema, { persist: true });
    }
    temaIsaretle(el, tema);
  }

  function gecerliTema() {
    return window.MergenTheme && typeof window.MergenTheme.get === 'function'
      ? window.MergenTheme.get() : 'dark';
  }

  function bagliMi() {
    var uygulama = window.Shiny?.shinyapp;
    return typeof window.Shiny?.setInputValue === 'function' &&
      (!uygulama || (uygulama.isConnected() && (!uygulama.$socket || uygulama.$socket.readyState === 1)));
  }

  function shinyGonder(ad, deger) {
    if (!bagliMi()) return false;
    try {
      window.Shiny.setInputValue(ad, deger, { priority: 'event' });
      return true;
    } catch (e) {
      return false;
    }
  }

  function basla() {
    var el = ekran();
    if (!el || durum.bitti || durum.bekliyor || !durum.mod) return;
    if (el.inert) return;
    var gec = el.querySelector('.mb-mod-gec');
    if (gec) gec.hidden = true;
    durum.bekliyor = true;
    sonIstek = Math.max(Date.now(), sonIstek + 1);
    durum.gonderilen = { mod: durum.mod, persona: durum.mod === 'kesif' ? durum.persona : null, zaman: sonIstek };
    el.setAttribute('aria-busy', 'true');
    durum.sure = window.setTimeout(function () { kayitSonucu(false); }, 15000);
    durum.baglantiBekliyor = !window.Shiny && !!window.jQuery;
    if (!durum.baglantiBekliyor) secimiGonder();
  }

  function secimiGonder() {
    if (!durum.bekliyor) return;
    durum.baglantiBekliyor = false;
    var butunlesik = durum.mod === 'kesif';

    // Bütünleşik modda karşılama konuşması ekran kapanırken hazırlanır.
    if (butunlesik && durum.persona) {
      shinyGonder('explore_preheat_initial_greeting', {
        mode: 'kesif', character: durum.persona, source: 'welcome', timestamp: Date.now()
      });
    }
    if (!shinyGonder('selected_experience_mode', {
      mode: durum.mod,
      character: butunlesik ? durum.persona : null,
      source: 'welcome',
      timestamp: durum.gonderilen.zaman
    })) kayitSonucu(false);
  }

  // Aynı seçimin yeniden gönderilmesi de önceki denemeyi geçersiz kılar.
  function kayitGuncel(ayar) {
    var istek = durum.gonderilen;
    return !!istek && !durum.bitti && istek.mod === durum.mod && ayar.experience_mode === istek.mod &&
      (ayar.startup_timestamp == null || ayar.startup_timestamp === istek.zaman) &&
      (!istek.persona || ayar.selected_character === istek.persona);
  }

  function kayitSonucu(basarili, ayar) {
    var el = ekran();
    if (!el || durum.bitti || (ayar ? !kayitGuncel(ayar) : !durum.bekliyor)) return;
    window.clearTimeout(durum.sure);
    durum.bekliyor = false;
    el.removeAttribute('aria-busy');
    if (!basarili) {
      var gec = el.querySelector('.mb-mod-gec');
      if (gec) gec.hidden = !ayar;
      el.querySelector('.mb-mod-not').textContent = ayar
        ? 'Tercihiniz kaydedilemedi. Yeniden deneyin veya yalnızca bu oturumda devam edin.'
        : 'Seçiminiz doğrulanamadı. Bağlantıyı kontrol edip yeniden deneyin.';
      return;
    }
    durum.gonderilen = null;
    tamamla(el);
  }

  function tamamla(el) {
    if (!shinyGonder('startup_mode_screen', { goster: false, ts: Date.now() })) {
      el.querySelector('.mb-mod-not').textContent = 'Açılış tamamlanamadı. Bağlantıyı kontrol edip yeniden deneyin.';
      return;
    }
    durum.bitti = true;
    el.inert = true;
    kapat(el);
  }

  function kapat(el) {
    durum.acik = false;
    el.classList.remove('mb-gorunur');
    el.classList.add('mb-kapaniyor');
    document.documentElement.classList.remove('mb-mod-ekrani-acik');
    var sure = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 420;
    window.setTimeout(function () {
      var aktif = document.activeElement;
      var odakBosta = !aktif || aktif === document.body || aktif === document.documentElement || el.contains(aktif);
      if (el.parentNode) el.parentNode.removeChild(el);
      var girdi = document.getElementById('user_input');
      if (odakBosta && girdi && !document.querySelector('.modal.in') && typeof girdi.focus === 'function') {
        try { girdi.focus({ preventScroll: true }); } catch (e) { /* odak zorunlu değil */ }
      }
    }, sure);
  }

  // Ok tuşları radyo grubunda seçimi taşır; Tab odak döngüsü ekranda kalır.
  function klavye(el, olay) {
    // Üstteki ekranın tuşları alttaki söyleşi kısayollarını çalıştırmaz.
    olay.stopPropagation();
    if (olay.isComposing) return;
    if (olay.key === 'Enter' && olay.repeat) { olay.preventDefault(); return; }
    if (olay.key === 'Tab') {
      var odaklanabilir = dugmeler(el, 'button:not([tabindex="-1"])').filter(function (d) {
        return !d.disabled && !d.hidden && !d.closest('[inert]') && d.offsetParent !== null;
      });
      if (odaklanabilir.length === 0) return;
      var ilk = odaklanabilir[0];
      var son = odaklanabilir[odaklanabilir.length - 1];
      if (olay.shiftKey && (document.activeElement === ilk || !odaklanabilir.includes(document.activeElement))) {
        olay.preventDefault();
        son.focus();
      } else if (!olay.shiftKey && document.activeElement === son) {
        olay.preventDefault();
        ilk.focus();
      }
      return;
    }

    var yon = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[olay.key];
    if (!yon || durum.bekliyor || !olay.target.closest) return;
    var mod = olay.target.closest('.mb-mod-secenek');
    var persona = olay.target.closest('.mb-mod-persona');
    var tema = olay.target.closest('.mb-mod-tema');
    var dugme = mod || persona || tema;
    if (!dugme) return;
    olay.preventDefault();
    var liste = dugmeler(el, mod ? '.mb-mod-secenek' : persona ? '.mb-mod-persona' : '.mb-mod-tema');
    var hedef = liste[(liste.indexOf(dugme) + yon + liste.length) % liste.length];
    if (mod) modSec(el, hedef.getAttribute('data-mode'));
    else if (persona) personaSec(el, hedef.getAttribute('data-character'));
    else temaSec(el, hedef.getAttribute('data-tema'));
    hedef.focus();
  }

  function bagla(el) {
    if (el.__mbModBagli) return;
    el.__mbModBagli = true;
    el.addEventListener('click', function (olay) {
      if (!olay.target.closest || el.inert || durum.bekliyor || durum.bitti) return;
      var gec = el.querySelector('.mb-mod-gec');
      if (gec && !gec.hidden && olay.target.closest('.mb-mod-gec')) { tamamla(el); return; }
      var mod = olay.target.closest('.mb-mod-secenek');
      if (mod) { modSec(el, mod.getAttribute('data-mode')); return; }
      var persona = olay.target.closest('.mb-mod-persona');
      if (persona) { personaSec(el, persona.getAttribute('data-character')); return; }
      var tema = olay.target.closest('.mb-mod-tema');
      if (tema) { temaSec(el, tema.getAttribute('data-tema')); return; }
      if (olay.target.closest('.mb-mod-basla')) basla();
    });
    el.addEventListener('keydown', function (olay) { klavye(el, olay); });
  }

  function secimeOdaklan() {
    var el = ekran();
    if (!el || !durum.acik || document.querySelector('.modal.in')) return;
    var secili = el.querySelector('.mb-mod-secenek.mb-secili');
    if (secili) secili.focus();
  }

  // Giriş hareketi, açılış katmanı kalktığında (kabuk kapısı bırakılınca) oynar.
  function kapiBirakilincaGoster(el) {
    var kok = document.documentElement;
    function goster() {
      if (!durum.acik || durum.bitti) return;
      el.inert = false;
      el.classList.add('mb-gorunur');
      secimeOdaklan();
    }
    if (!kok.classList.contains(KAPI_SINIFI) || typeof window.MutationObserver !== 'function') {
      window.requestAnimationFrame(goster);
      return;
    }
    var gozcu = new window.MutationObserver(function () {
      if (kok.classList.contains(KAPI_SINIFI)) return;
      gozcu.disconnect();
      goster();
    });
    gozcu.observe(kok, { attributes: true, attributeFilter: ['class'] });
  }

  function goster() {
    var el = ekran();
    if (!el || durum.acik || durum.bitti) return;
    durum.acik = true;

    // Ekran gövdeye taşınır: kabuk katmanlarının yığın bağlamından bağımsız
    // olarak üst çubuk ve kenar çubuğunun üstünde durur.
    if (el.parentNode !== document.body) document.body.appendChild(el);

    var ayar = ayarlariOku();
    modSec(el, MODLAR.indexOf(ayar.experience_mode) !== -1 ? ayar.experience_mode : VARSAYILAN_MOD);
    personaSec(el, ayar.selected_character);
    temaIsaretle(el, gecerliTema());
    bagla(el);

    el.inert = true;
    el.hidden = false;
    document.documentElement.classList.add('mb-mod-ekrani-acik');
    kapiBirakilincaGoster(el);
  }

  // Ekran gösterilmeyecekse işaretleme DOM'dan kaldırılır.
  function kaldir() {
    var el = ekran();
    if (!el || durum.acik) return;
    if (el.parentNode) el.parentNode.removeChild(el);
  }

  function gerekliMi() {
    if (!ekran()) return false;
    var ayar = ayarlariOku();
    var gecerliMod = MODLAR.indexOf(ayar.experience_mode) !== -1;
    // Eski sürümde seçim ve giriş atlama tercihi ayrı saklanıyordu.
    if (ayar.experience_mode_chosen !== true) return !gecerliMod && ayar.skip_intro !== true;
    return !gecerliMod || ['enable_followups', 'enable_background_music', 'enable_tts_audio', 'enable_ai_expert']
      .some(function (ad) { return typeof ayar[ad] !== 'boolean'; });
  }

  window.MergenModEkrani = { gerekliMi: gerekliMi, goster: goster, kaldir: kaldir, kayitGuncel: kayitGuncel, kayitSonucu: kayitSonucu };
  if (window.jQuery) {
    window.jQuery(document).on('shiny:disconnected', function () { kayitSonucu(false); })
      .on('shiny:connected', function () {
        if (durum.bitti) shinyGonder('startup_mode_screen', { goster: false, ts: Date.now() });
        else if (durum.baglantiBekliyor) secimiGonder();
      })
      .on('hidden.bs.modal', function (olay) {
        if (olay.target.closest('.api-key-choice-modal-root')) secimeOdaklan();
      });
  }

  // Sunucudan gelen mod değişimi Ayarlar > Persona seçeneklerini eşitler.
  function ayarModuIsleyicisi() {
    if (!window.Shiny || typeof window.Shiny.addCustomMessageHandler !== 'function') return;
    window.Shiny.addCustomMessageHandler('updateSettingsMode', function (veri) {
      if (!veri || !veri.mode) return;
      if (window.ModeSelection) window.ModeSelection.isaretle(veri.mode);
    });
  }
  if (window.Shiny && typeof window.Shiny.addCustomMessageHandler === 'function') {
    ayarModuIsleyicisi();
  } else if (window.jQuery) {
    window.jQuery(document).one('shiny:sessioninitialized', ayarModuIsleyicisi);
  }
})();
