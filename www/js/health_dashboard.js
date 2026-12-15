// ==============================================================================
// Dosya Yolu: www/js/health_dashboard.js
// Açıklama: Yönetici panelinin ortak ipuçları ve Sistem Durumu panosu.
// ==============================================================================

(function() {
  // Tek katman, kartların dönüşüm ve kaydırma bağlamları dışında kalır.
  const selector = "[data-admin-tooltip], [data-health-tooltip]";
  const tip = document.createElement("div");
  tip.className = "admin-tooltip";
  tip.id = "admin-tooltip";
  tip.setAttribute("role", "tooltip");
  let active = null;

  function removeHealthTooltips() {
    if (!active) return;
    if (active.getAttribute("aria-describedby") === tip.id) {
      active.removeAttribute("aria-describedby");
    }
    active = null;
    tip.remove();
    document.removeEventListener("scroll", position, true);
    window.removeEventListener("resize", position);
    document.removeEventListener("keydown", escape);
  }

  function escape(event) {
    if (event.key === "Escape") removeHealthTooltips();
  }

  function position() {
    if (!active) return;
    if (!active.isConnected) return removeHealthTooltips();
    const rect = active.getBoundingClientRect();
    const bounds = active.closest(".admin-scrollable-content").getBoundingClientRect();
    if (!rect.width || rect.bottom <= bounds.top || rect.top >= bounds.bottom) {
      removeHealthTooltips();
      return;
    }
    const gap = 8;
    const width = document.documentElement.clientWidth;
    const height = document.documentElement.clientHeight;
    const x = rect.left + (rect.width - tip.offsetWidth) / 2;
    const below = rect.bottom + gap;
    const y = below + tip.offsetHeight + gap <= height ? below : rect.top - gap - tip.offsetHeight;
    tip.style.left = Math.max(gap, Math.min(x, width - tip.offsetWidth - gap)) + "px";
    tip.style.top = Math.max(gap, y) + "px";
  }

  // DNS sonuçları ilk sağlık çiziminden sonra da gelebilir. Yalnızca renderUI
  // köklerinin doğrudan çocuklarını izle; grafik içindeki değişiklikleri izleme.
  const changes = new MutationObserver(function(records) {
    if (active && !active.isConnected) removeHealthTooltips();
    if (records.some(record => record.target.closest(".health-dashboard-container"))) {
      initHealthTooltips();
    }
  });

  function show(event) {
    const target = event.target.closest(selector);
    if (!target || target === active) return;
    removeHealthTooltips();
    const text = target.dataset.adminTooltip || target.dataset.healthTooltip;
    if (!text) return;
    active = target;
    tip.textContent = text;
    document.body.appendChild(tip);
    if (!target.hasAttribute("aria-describedby") && target.getAttribute("aria-label") !== text) {
      target.setAttribute("aria-describedby", tip.id);
    }
    document.addEventListener("scroll", position, true);
    window.addEventListener("resize", position);
    document.addEventListener("keydown", escape);
    position();
  }

  function leave(event) {
    if (!active || !active.contains(event.target)) return;
    if (event.relatedTarget instanceof Node && active.contains(event.relatedTarget)) return;
    if (event.type === "mouseout" && active.matches(":focus-visible")) return;
    removeHealthTooltips();
  }

  function showCopyToast(message, type) {
    var toast = document.createElement("div");
    toast.className = "health-copy-toast " + (type || "success");
    toast.textContent = message;
    document.body.appendChild(toast);

    window.setTimeout(function() {
      toast.classList.add("show");
    }, 20);

    window.setTimeout(function() {
      toast.classList.remove("show");
      window.setTimeout(function() {
        if (toast.parentNode) {
          toast.parentNode.removeChild(toast);
        }
      }, 260);
    }, 2400);
  }

  function fallbackCopyText(text) {
    var textArea = document.createElement("textarea");
    textArea.value = text;
    textArea.setAttribute("readonly", "readonly");
    textArea.style.position = "fixed";
    textArea.style.left = "-9999px";
    textArea.style.top = "-9999px";
    document.body.appendChild(textArea);
    textArea.focus();
    textArea.select();

    var ok = false;
    try {
      ok = document.execCommand("copy");
    } catch (e) {
      ok = false;
    }

    document.body.removeChild(textArea);
    return ok;
  }

  function copyTextToClipboard(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text).then(function() {
        return true;
      }).catch(function() {
        return fallbackCopyText(text);
      });
    }

    return Promise.resolve(fallbackCopyText(text));
  }

  function bindHealthPathButtons() {
    if (!window.jQuery) {
      return;
    }

    jQuery(document)
      .off("click.healthPath", ".health-path-copy-btn")
      .on("click.healthPath", ".health-path-copy-btn", function(event) {
        event.preventDefault();
        event.stopPropagation();
        removeHealthTooltips();

        var path = this.getAttribute("data-health-path") || "";
        if (!path) {
          showCopyToast("Kopyalanacak yol bulunamadı.", "error");
          return;
        }

        copyTextToClipboard(path).then(function(ok) {
          if (ok) {
            showCopyToast("Klasör yolu panoya kopyalandı. Windows Dosya Gezgini adres çubuğuna yapıştırıp Enter'a basın.", "success");
          } else {
            showCopyToast("Yol otomatik kopyalanamadı. Lütfen yolu elle seçip kopyalayın.", "error");
          }
        });
      });
  }

  function initHealthTooltips() {
    document.querySelectorAll(".health-dashboard-container [data-health-tooltip]:not([tabindex])")
      .forEach(function(node) { node.tabIndex = 0; });
  }

  function bootstrapHealthDashboard() {
    bindHealthPathButtons();
    initHealthTooltips();
    document.querySelectorAll(".admin-scrollable-content > .shiny-html-output")
      .forEach(function(root) { changes.observe(root, { childList: true }); });
    jQuery(".admin-scrollable-content")
      .on("mouseover focusin", show)
      .on("mouseout focusout", leave);
    jQuery(document).on("hide.bs.tab show.bs.modal", removeHealthTooltips);
  }

  if (window.Shiny && Shiny.addCustomMessageHandler) {
    Shiny.addCustomMessageHandler("initHealthTooltips", function(message) {
      initHealthTooltips();
    });
    Shiny.addCustomMessageHandler("removeHealthTooltips", function(message) {
      if (active && !active.isConnected) removeHealthTooltips();
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", bootstrapHealthDashboard);
  } else {
    bootstrapHealthDashboard();
  }

  window.addEventListener("beforeunload", removeHealthTooltips);
  window.addEventListener("blur", removeHealthTooltips);
})();