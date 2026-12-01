/* ==============================================================================
 * Dosya Yolu: www/js/tools_model_lock.js
 * Açıklama:   Merkezi araç kilidi yöneticisi: herhangi bir araç (Görsel
 *             Uzmanı, Dosya Özetleme, Proje ve Kaynak Analizi, Excel Analizi,
 *             Kod Uzmanı, Süreç, Uygulama Uzmanı) aktifken sohbet ekranındaki
 *             "Model Değiştir" düğmesini ve Yapılandırma sayfasındaki "Model
 *             Seçimi" dropdown'ını tematik şekilde devre dışı bırakır, hover
 *             tooltip'i ile sebebi açıklar.
 *
 *             Bu yönetici, ayrı araç JS dosyalarının (analysis_tools.js,
 *             summarization_tools.js, image_tools.js, excel_coding_deep_thinking.js)
 *             birbirinden bağımsız aldığı "kilitle/aç" kararlarını DOM
 *             durumuna bakarak tek bir noktada birleştirir.
 * ============================================================================== */

(function() {
  "use strict";

  // Sunucu tarafından ilan edilen aktif araç kilidi etiketi. Süreç Yönetimi ve
  // Uygulama Uzmanı gibi sohbet kontrol paneli OLMAYAN araçlarda kilit sinyali
  // DOM tespiti yerine sunucudan (server-authoritative) gelir.
  var serverLockLabel = null;

  var panelTools = [
    { id: "image_chat_controls",    label: "Görsel Uzmanı" },
    { id: "summary_chat_controls",  label: "Dosya Özetleme" },
    { id: "analysis_chat_controls", label: "Proje ve Kaynak Analizi" },
    { id: "excel_chat_controls",    label: "Excel Analizi" },
    { id: "coding_chat_controls",   label: "Kod Uzmanı" }
  ];

  function detectActiveTools() {
    return panelTools.filter(function(tool) {
      var el = document.getElementById(tool.id);
      return el && !el.classList.contains("hidden");
    }).map(function(tool) { return tool.label; });
  }

  function applyChatModelLock(activeLabels) {
    var wrapper = document.querySelector(".model-selector-wrapper");
    if (!wrapper) return;

    if (activeLabels.length === 0) {
      wrapper.classList.remove("tool-mode-locked", "model-selector-locked");
      wrapper.style.opacity = "1";
      wrapper.style.pointerEvents = "auto";
      wrapper.removeAttribute("data-tool-lock-tooltip");
      wrapper.setAttribute("title", "Model Değiştir");
      return;
    }

    var reason = activeLabels[0] + " aracı aktif iken model değiştirilemez. Bu araç yalnızca kendi özel modeli ile çalışır.";
    wrapper.classList.add("tool-mode-locked", "model-selector-locked");
    wrapper.style.opacity = "0.55";
    wrapper.style.pointerEvents = "none";
    wrapper.setAttribute("title", reason);
    wrapper.setAttribute("data-tool-lock-tooltip", reason);
  }

  function applySettingsModelLock(activeLabels) {
    // Yapılandırma sayfasındaki Model Seçimi dropdown'u namespace prefiksli.
    var select = document.getElementById("settings_yapilandirma_module-model_selection");
    if (!select) return;

    // Komşu container (setting-item) üzerinden görsel kilit uygulanır;
    // dropdown'un kendi disabled durumu da ayarlanır.
    var container = select.closest(".setting-item") || select.parentElement;

    if (activeLabels.length === 0) {
      select.disabled = false;
      if (container) {
        container.classList.remove("tool-mode-locked");
        container.removeAttribute("data-tool-lock-tooltip");
        container.removeAttribute("title");
      }
      return;
    }

    var reason = activeLabels[0] + " aracı aktif iken model değiştirilemez. Aracı kapatmak için Yapılandırma'da ilgili aracın seçim kutusunu kaldırın.";
    select.disabled = true;
    if (container) {
      container.classList.add("tool-mode-locked");
      container.setAttribute("title", reason);
      container.setAttribute("data-tool-lock-tooltip", reason);
    }
  }

  // Bir Shiny paketi önce eski panelleri kapatıp sonra yeni paneli ve
  // sunucu kilidini açabilir. Ara durumu değil, çizimden önce son durumu uygula.
  var refreshQueued = false;
  function refresh() {
    if (refreshQueued) return;
    refreshQueued = true;
    window.requestAnimationFrame(function() {
      refreshQueued = false;
      var active = detectActiveTools();
      if (serverLockLabel && active.indexOf(serverLockLabel) === -1) {
        active = [serverLockLabel].concat(active);
      }
      applyChatModelLock(active);
      applySettingsModelLock(active);
    });
  }

  // Sunucu, panelsiz araçlar (Süreç/Uygulama) için kilit etiketini bildirir.
  // Boş/null etiket kilidi serbest bırakır.
  function setServerLock(label) {
    serverLockLabel = (typeof label === "string" && label.length) ? label : null;
    refresh();
  }

  // Diğer tool JS dosyaları toggle*Mode handler'ları içerisinden çağırabilir.
  window.MergenToolModelLock = {
    refresh: refresh,
    detect: detectActiveTools,
    setServerLock: setServerLock
  };

  // Sunucu otoriter kilit mesajı: Süreç/Uygulama gibi panelsiz araçlar aktif
  // olduğunda model seçimi kilitlenir. active=FALSE kilidi serbest bırakır.
  if (window.Shiny && typeof Shiny.addCustomMessageHandler === "function") {
    Shiny.addCustomMessageHandler("setToolModelLock", function(data) {
      if (!data || !data.active) {
        setServerLock(null);
      } else {
        setServerLock(data.label || "Bu araç");
      }
    });
  }

  // DOM değişimleri (sohbet sekmesi yeniden render edilebilir) için defensiv
  // gözlemci: input-actions blokunda hidden sınıfının değişmesi takip edilir.
  function bindObserver() {
    var actions = document.querySelector(".input-actions");
    if (!actions || actions.dataset.toolLockObserver === "1") return;
    actions.dataset.toolLockObserver = "1";

    var observer = new MutationObserver(function(records) {
      if (records.some(function(record) {
        return panelTools.some(function(tool) { return record.target.id === tool.id; });
      })) refresh();
    });

    observer.observe(actions, {
      attributes: true,
      attributeFilter: ["class"],
      subtree: true
    });
  }

  function safeStart() {
    try {
      bindObserver();
      refresh();
    } catch (e) {
      // Yüklemeyi engelleyecek şekilde hata fırlatma; sadece konsola yaz.
      if (window.console && console.warn) {
        console.warn("[TOOL_MODEL_LOCK] safeStart hatası:", e);
      }
    }
  }

  document.addEventListener("DOMContentLoaded", safeStart);

  // Shiny bağlandıktan sonra ilk render gecikmeli olabilir, gözlemciyi yeniden bağla.
  // jQuery yüklü değilse sessizce atla.
  if (window.jQuery) {
    window.jQuery(document).on("shiny:connected.toolModelLock shiny:sessioninitialized.toolModelLock", function() {
      setTimeout(safeStart, 80);
    });
  }

  console.log("[TOOL_MODEL_LOCK] Yüklendi");
})();
