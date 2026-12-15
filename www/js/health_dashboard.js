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
  const viewport = window.visualViewport;
  let active = null;
  let focused = null;

  function removeHealthTooltips() {
    focused = null;
    display(null);
  }

  function keydown(event) {
    if (event.key === "Escape") return removeHealthTooltips();
    if (tip.hidden || tip.scrollHeight <= tip.clientHeight || event.target !== active) return;
    if (event.key === "PageDown" || event.key === "PageUp") {
      event.preventDefault();
      tip.scrollTop += (event.key === "PageDown" ? 1 : -1) * tip.clientHeight;
    }
  }

  function position() {
    if (!active) return;
    if (!active.isConnected) return removeHealthTooltips();
    const rect = active.getBoundingClientRect();
    const left = viewport?.offsetLeft || 0;
    const top = viewport?.offsetTop || 0;
    const width = viewport?.width || document.documentElement.clientWidth;
    const height = viewport?.height || document.documentElement.clientHeight;
    let x1 = Math.max(left, rect.left), x2 = Math.min(left + width, rect.right);
    let y1 = Math.max(top, rect.top), y2 = Math.min(top + height, rect.bottom);
    // Yalnızca hedefin görünür bölümüne bağlan, iç kaydırma kutularını da hesaba kat.
    for (let node = active.parentElement; node && node !== document.body; node = node.parentElement) {
      const style = getComputedStyle(node);
      if (style.overflowX === "visible" && style.overflowY === "visible") continue;
      const box = node.getBoundingClientRect();
      if (style.overflowX !== "visible") {
        x1 = Math.max(x1, box.left);
        x2 = Math.min(x2, box.right);
      }
      if (style.overflowY !== "visible") {
        y1 = Math.max(y1, box.top);
        y2 = Math.min(y2, box.bottom);
      }
    }
    tip.hidden = x1 >= x2 || y1 >= y2 || getComputedStyle(active).visibility !== "visible";
    if (tip.hidden) return;
    const gap = 8;
    const above = y1 - top - gap, below = top + height - y2 - gap;
    tip.style.maxWidth = Math.min(320, width - 2 * gap) + "px";
    tip.style.maxHeight = Math.max(above, below, height / 3) + "px";
    const scrollable = tip.scrollHeight > tip.clientHeight;
    tip.style.pointerEvents = scrollable ? "auto" : "";
    const space = scrollable ? 0 : gap;
    const x = (x1 + x2 - tip.offsetWidth) / 2;
    const y = below >= tip.offsetHeight + space || below >= above ? y2 + space : y1 - space - tip.offsetHeight;
    tip.style.left = Math.max(left + gap, Math.min(x, left + width - tip.offsetWidth - gap)) + "px";
    tip.style.top = Math.max(top + gap, Math.min(y, top + height - tip.offsetHeight - gap)) + "px";
  }

  // Geç yüklenen tablo ve grafikler açık hedefi kaydırabilir.
  const layout = new ResizeObserver(position);
  function display(target) {
    if (active === target) return;
    if (active) {
      if (active.getAttribute("aria-describedby") === tip.id) active.removeAttribute("aria-describedby");
      layout.disconnect();
      document.removeEventListener("scroll", position, true);
      window.removeEventListener("resize", position);
      viewport?.removeEventListener("scroll", position);
      viewport?.removeEventListener("resize", position);
      document.removeEventListener("keydown", keydown);
      tip.remove();
    }
    active = target;
    if (!active) return;
    tip.textContent = active.dataset.adminTooltip || active.dataset.healthTooltip;
    document.body.appendChild(tip);
    tip.scrollTop = 0;
    if (!active.hasAttribute("aria-describedby") && active.getAttribute("aria-label") !== tip.textContent) {
      active.setAttribute("aria-describedby", tip.id);
    }
    const root = active.closest(".shiny-html-output");
    if (root) layout.observe(root);
    document.addEventListener("scroll", position, true);
    window.addEventListener("resize", position);
    viewport?.addEventListener("scroll", position);
    viewport?.addEventListener("resize", position);
    document.addEventListener("keydown", keydown);
    position();
  }

  function trigger(node) {
    const target = node?.closest?.(selector + ", input, select, textarea, button, a, [tabindex], [contenteditable]");
    return target?.matches(selector) && (target.dataset.adminTooltip || target.dataset.healthTooltip) ? target : null;
  }

  function interact(event) {
    const target = trigger(event.target);
    if (event.type === "focusin") {
      focused = target === event.target ? target : null;
      display(focused);
    } else if (event.type === "focusout") {
      if (active === focused) display(null);
      focused = null;
    } else if (event.type === "mouseover") {
      if (target === trigger(event.relatedTarget)) return;
      if (target && target !== document.activeElement && target.contains(document.activeElement)) return;
      // İç denetim kendi açıklamasını taşıyabilir, üst öğenin açıklamasını devralmaz.
      display(target || (focused?.contains(event.target) ? null : focused));
    } else if (target === active && event.relatedTarget !== tip && trigger(event.relatedTarget) !== target) {
      display(focused);
    }
  }

  // DNS sonuçları ilk sağlık çiziminden sonra da gelebilir.
  const changes = new MutationObserver(function() {
    if (focused && !focused.isConnected) focused = null;
    if (active && !active.isConnected) display(focused);
    initHealthTooltips();
  });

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
    for (const node of document.querySelectorAll(".health-dashboard-container [data-health-tooltip]:not([tabindex])")) {
      node.tabIndex = 0;
    }
  }

  function bootstrapHealthDashboard() {
    bindHealthPathButtons();
    initHealthTooltips();
    for (const root of document.querySelectorAll(".admin-scrollable-content > .shiny-html-output")) {
      changes.observe(root, { childList: true });
    }
    jQuery(".admin-scrollable-content").on("mouseover mouseout focusin focusout", interact);
    tip.addEventListener("mouseleave", function() { display(focused); });
    jQuery(document).on("hide.bs.tab show.bs.modal", removeHealthTooltips);
  }

  if (window.Shiny && Shiny.addCustomMessageHandler) {
    Shiny.addCustomMessageHandler("initHealthTooltips", function(message) {
      initHealthTooltips();
    });
    Shiny.addCustomMessageHandler("removeHealthTooltips", function(message) {
      if (active?.hasAttribute("data-health-tooltip")) removeHealthTooltips();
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