// www/js/app_loading_lane.js
// Dosya Yolu: www/js/app_loading_lane.js
// Açıklama: Başlangıç deneyimi şeridi (startup lane) istemci çözümleyicisi ve
//   ilk açılış şerit seçicisi. R/helpers_startup_lane.R içindeki saf sunucu
//   yardımcılarının istemci eşleniğidir; iki taraf aynı sözleşmeyi paylaşır.
//
//   Şeritler:
//     - fast_lane : Hızlı Başlangıç. Deneyim modu ekranı ve açılış müziği
//                   atlanır; kullanıcı doğrudan Ana Söyleşi'ye iner. Diğer
//                   sayfalar gerektiğinde yüklenir.
//     - rich_lane : Zengin Deneyim. İlk açılışta deneyim modu ekranı
//                   (js/startup_mode_screen.js) gösterilir; sayfalar açılışta
//                   hazırlanır.
//
//   Çözümleme önceliği:
//     1) localStorage mergen_settings.startup_lane (kullanıcı tercihi)
//     2) window.__mergenStartupLaneEnvDefault (MERGEN_STARTUP_LANE dağıtım
//        varsayılanı; R/module_app_loading.R gömer)
//     3) ask_once -> ilk açılış şerit seçicisi gösterilir
//
//   Seçici iki sade satırdan oluşur; seçim anında localStorage'a yazılır
//   (bir sonraki açılışta tekrar sorulmaz). Altındaki Görünüm düğmeleri
//   uygulama temasını MergenTheme ile hemen değiştirir.
//
//   Bu dosya R/module_app_loading.R tarafından açılış katmanına satır içi
//   gömülür (app_loading.js'ten ÖNCE) ve bilinçli olarak normal UI varlık
//   manifestine eklenmez.

(function () {
  "use strict";

  var SETTINGS_KEY = "mergen_settings";
  var LANES = ["fast_lane", "rich_lane"];

  var resolvedLane = null;      // "fast_lane" | "rich_lane" | null (seçim bekliyor)
  var resolvedSource = null;    // "stored" | "selector" | "env_default"
  var callbacks = [];
  var selectorOpen = false;
  var shinyNotifyTimer = null;

  function normalizeLane(value) {
    if (typeof value !== "string") return null;
    var v = value.toLowerCase().replace(/^\s+|\s+$/g, "");
    if (v === "fast_lane" || v === "fast" || v === "hizli") return "fast_lane";
    if (v === "rich_lane" || v === "rich" || v === "normal" || v === "zengin") return "rich_lane";
    return null;
  }

  function readSettingsObject() {
    try {
      var raw = window.localStorage.getItem(SETTINGS_KEY);
      if (!raw) return null;
      var parsed = JSON.parse(raw);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        return parsed;
      }
    } catch (e) {}
    return null;
  }

  function readStoredLane() {
    var settings = readSettingsObject();
    if (settings) {
      return normalizeLane(settings.startup_lane);
    }
    return null;
  }

  function persistLane(lane) {
    if (LANES.indexOf(lane) === -1) return;
    try {
      var settings = readSettingsObject() || {};
      settings.startup_lane = lane;
      window.localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
    } catch (e) {}
  }

  function envDefaultLane() {
    return normalizeLane(window.__mergenStartupLaneEnvDefault || "");
  }

  // mergen-fast-lane sınıfı şeride özel stilleri (statik karşılama zemini,
  // gizlenen Deneyim Modu seçenekleri vb.) sürer.
  function applyLaneClasses(lane) {
    var html = document.documentElement;
    if (!html) return;
    html.classList.toggle("mergen-fast-lane", lane === "fast_lane");
  }

  // source: "stored" (kayıtlı kullanıcı tercihi), "selector" (ilk açılış
  // seçimi) veya "env_default" (dağıtım varsayılanı). Sunucu yalnızca gerçek
  // kullanıcı seçimlerini ayar durumuna yazar; dağıtım varsayılanı kullanıcı
  // tercihi olarak KALICILAŞTIRILMAZ (operatör varsayılanı değişebilmeli).
  function notifyShiny(lane, source) {
    if (shinyNotifyTimer) {
      window.clearTimeout(shinyNotifyTimer);
      shinyNotifyTimer = null;
    }
    if (window.Shiny && typeof window.Shiny.setInputValue === "function") {
      try {
        window.Shiny.setInputValue("startup_lane_resolved", {
          lane: lane,
          source: source || "stored",
          ts: Date.now()
        }, { priority: "event" });
        return;
      } catch (e) {}
    }
    // Shiny henüz hazır değilse kısa aralıklarla yeniden dene.
    shinyNotifyTimer = window.setTimeout(function () {
      notifyShiny(lane, source);
    }, 120);
  }

  function fireCallbacks(lane) {
    var pending = callbacks;
    callbacks = [];
    for (var i = 0; i < pending.length; i++) {
      try {
        pending[i](lane);
      } catch (e) {}
    }
  }

  function commitLane(lane, opts) {
    opts = opts || {};
    lane = normalizeLane(lane);
    if (!lane) return;

    resolvedLane = lane;
    // Kaynak da şerit gibi mevcut çözümün parçasıdır. Ayarlar sayfası veya
    // dış API üzerinden yapılan programatik değişimlerde eski kaynağı
    // (özellikle env_default) taşımak, sonraki köprülerin kullanıcı seçimini
    // dağıtım varsayılanı gibi yorumlamasına yol açabilir. Açık source yoksa
    // kalıcı yazılan değişimleri kullanıcı tercihi (stored), kalıcı olmayan
    // canlı uygulamaları da mevcut kullanıcı durumunun güncellenmesi olarak
    // işaretle; eski kaynağı koruma.
    resolvedSource = opts.source || "stored";
    if (opts.persist === true) {
      persistLane(lane);
    }
    applyLaneClasses(lane);
    if (opts.notifyShiny !== false) {
      notifyShiny(lane, opts.source);
    }
    fireCallbacks(lane);
  }

  // ------------------------------------------------------------------
  // İlk açılış şerit seçicisi (lacivert zemin, iki seçenek satırı)
  // ------------------------------------------------------------------
  function selectorEl() {
    return document.getElementById("mergen-lane-select");
  }

  function hideSelector() {
    var el = selectorEl();
    if (el) {
      el.inert = true;
      el.classList.remove("mlane-visible");
      window.setTimeout(function () {
        if (el.parentNode) el.parentNode.removeChild(el);
      }, 420);
    }
    selectorOpen = false;
  }

  function bindSelectorCard(card) {
    if (!card || card.__mlaneBound) return;
    card.__mlaneBound = true;

    function choose() {
      if (!selectorOpen) return;
      var lane = normalizeLane(card.getAttribute("data-lane"));
      if (!lane) return;
      // Kullanıcı seçimi kalıcıdır: bir sonraki açılışta tekrar sorulmaz.
      commitLane(lane, { persist: true, source: "selector" });
      hideSelector();
    }

    card.addEventListener("click", choose);
    card.addEventListener("keydown", function (ev) {
      if (ev && (ev.key === "Enter" || ev.key === " " || ev.key === "Spacebar")) {
        ev.preventDefault();
        choose();
      }
    });
  }

  // Görünüm (Koyu/Açık): tema yöneticisi yüklüyse onun üzerinden uygulanır;
  // değilse öznitelik ve kayıtlı tercih doğrudan yazılır, tema yöneticisi
  // açılışta aynı tercihi okur.
  function applyTheme(theme) {
    if (theme !== "dark" && theme !== "light") return;
    if (window.MergenTheme && typeof window.MergenTheme.set === "function") {
      window.MergenTheme.set(theme, { persist: true });
      return;
    }
    document.documentElement.setAttribute("data-theme", theme);
    try {
      var settings = readSettingsObject() || {};
      settings.theme = theme;
      window.localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
    } catch (e) {}
  }

  function bindThemeButtons(el) {
    var buttons = el.querySelectorAll(".mlane-tema");
    function mark() {
      var current = document.documentElement.getAttribute("data-theme") === "light" ? "light" : "dark";
      for (var i = 0; i < buttons.length; i++) {
        buttons[i].setAttribute("aria-pressed",
          buttons[i].getAttribute("data-tema") === current ? "true" : "false");
      }
    }
    for (var i = 0; i < buttons.length; i++) {
      if (buttons[i].__mlaneBound) continue;
      buttons[i].__mlaneBound = true;
      buttons[i].addEventListener("click", function (ev) {
        applyTheme(ev.currentTarget.getAttribute("data-tema"));
        mark();
      });
    }
    mark();
  }

  function showSelector() {
    var el = selectorEl();
    if (!el) {
      // Seçici işaretlemesi yoksa güvenli varsayılan: zengin deneyim
      // (mevcut davranış), kalıcılaştırmadan ve kullanıcı tercihi saymadan.
      commitLane("rich_lane", { persist: false, source: "env_default" });
      return;
    }

    // SSO ön-uç yönlendirmesi başladıysa bu sayfa Keycloak'a sıçramak
    // üzeredir; seçiciyi göstermek anlamsızdır. Şerit çözümü sonraki gerçek
    // açılışta yapılır.
    if (window.__mergenSsoPreflightRedirecting === true) {
      return;
    }

    selectorOpen = true;
    el.removeAttribute("hidden");
    // Görünürlük sınıfı bir sonraki karede eklenir ki giriş geçişi oynasın.
    window.requestAnimationFrame(function () {
      if (selectorOpen) el.classList.add("mlane-visible");
    });

    var cards = el.querySelectorAll(".mlane-card");
    for (var i = 0; i < cards.length; i++) {
      bindSelectorCard(cards[i]);
    }
    bindThemeButtons(el);
    // Klavye erişimi: odak diyalog başlığına alınır (ekran okuyucu soruyu
    // duyurur); Tab ilk seçeneğe geçer. Böylece açılışta hiçbir seçenek
    // önerilmiş gibi vurgulanmaz.
    var baslik = el.querySelector(".mlane-title");
    if (baslik && typeof baslik.focus === "function") {
      window.setTimeout(function () {
        if (!selectorOpen || document.querySelector(".modal.in")) return;
        try { baslik.focus(); } catch (e) {}
      }, 60);
    }
  }

  // ------------------------------------------------------------------
  // Dış API
  // ------------------------------------------------------------------
  window.MergenStartupLane = {
    get: function () {
      return resolvedLane;
    },
    // Çözüm kaynağı: sunucu köprüsü startup_lane_resolved'u yeniden
    // gönderdiğinde de kaynak korunur; dağıtım varsayılanı kullanıcı
    // tercihi gibi kalıcılaşamaz.
    getSource: function () {
      return resolvedSource;
    },
    isFast: function () {
      return resolvedLane === "fast_lane";
    },
    needsSelection: function () {
      return resolvedLane === null;
    },
    isSelectorOpen: function () {
      return selectorOpen;
    },
    whenResolved: function (cb) {
      if (typeof cb !== "function") return;
      if (resolvedLane) {
        try { cb(resolvedLane); } catch (e) {}
        return;
      }
      callbacks.push(cb);
    },
    set: function (lane, opts) {
      commitLane(lane, opts || { persist: true });
    }
  };

  // Ayarlar sayfasından şerit değişimi: sınıflar/durum anında uygulanır;
  // kalıcılaştırma saveSettings mesajıyla ayrıca yapılır (çift yazım yok).
  function installApplyLaneHandler() {
    if (!window.Shiny || !window.Shiny.addCustomMessageHandler) {
      window.setTimeout(installApplyLaneHandler, 150);
      return;
    }
    if (window.__mergenApplyStartupLaneInstalled) return;
    window.__mergenApplyStartupLaneInstalled = true;
    window.Shiny.addCustomMessageHandler("applyStartupLane", function (data) {
      if (!data || !data.lane) return;
      commitLane(data.lane, { persist: false, notifyShiny: false });
    });
  }

  // ------------------------------------------------------------------
  // Çözümleme: kayıtlı tercih > ortam varsayılanı > ilk açılış seçicisi
  // ------------------------------------------------------------------
  function resolveOnBoot() {
    var stored = readStoredLane();
    if (stored) {
      commitLane(stored, { persist: false, source: "stored" });
      return;
    }

    var envLane = envDefaultLane();
    if (envLane) {
      // Dağıtım varsayılanı kullanıcı tercihi olarak KALICI YAZILMAZ;
      // operatör varsayılanı değiştirirse yeni değer etkili olur.
      commitLane(envLane, { persist: false, source: "env_default" });
      return;
    }

    showSelector();
  }

  installApplyLaneHandler();

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", resolveOnBoot);
  } else {
    resolveOnBoot();
  }
})();
