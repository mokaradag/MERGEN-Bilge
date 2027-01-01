/* =============================================================
 * premium_reasoning.js
 * Yanıt beklenirken görünen durum satırı ve modelin düşünce akışı.
 *
 * - Metin gelmeden önce: yanıt başlığının altında tek satırlık durum.
 * - Düşünce metni gelince: aynı yerde "Düşünüyor" bloğu.
 * - Yanıt başlayınca: aynı blok kapanıp yanıtın üstünde kalır.
 *
 * Görünüm (sade satır, ince kart, canlı tek satır) Ayarlar'dan gelir ve gövde
 * sınıfıyla CSS'te uygulanır; işaretleme üçünde de aynıdır.
 *
 * Blok, geçmişten yüklenen yanıtlarda sunucunun çizdiği arşivle aynı
 * işaretlemeyi kullanır (bkz. build_reasoning_details_block); böylece akış
 * bittiğinde ve söyleşi yeniden açıldığında aynı görünüm elde edilir.
 * ============================================================= */

(function () {
  "use strict";

  if (window.PremiumReasoning && window.PremiumReasoning.__initialized) {
    return;
  }

  var LIVE_TITLE = "Düşünüyor";
  var DONE_TITLE = "Düşünce Akışı";

  // Düşünce metni göndermeyen isteklerde durum satırı bu sırayla ilerler.
  var PHASES = [
    "Soru çözümleniyor",
    "Bağlam toplanıyor",
    "Yanıt planlanıyor",
    "Yanıt hazırlanıyor"
  ];
  var PHASE_INTERVAL_MS = 1800;
  var SHELL_RETRY_MS = 40;
  var SHELL_RETRY_LIMIT = 50;
  // Tek satırlık görünümde metin kapalı başlar; satırda son düşünce akar.
  var SINGLE_LINE_CLASS = "dusunme-tek-satir";
  var LIVE_LINE_CHARS = 240;

  // idle | preparing | live | streaming
  var state = "idle";
  var finalized = false;
  var msgId = null;
  var requestId = null;
  // Biten isteğin geç kalan parçası yeni bir blok açmasın.
  var closedRequestId = null;
  var reasoningBuffer = "";
  var startedAt = null;
  var timerId = null;
  var shellTimeoutId = null;
  var simulatedMode = false;
  var phaseTimerId = null;
  var phaseIndex = 0;

  var statusRow = null;
  var block = null;
  var userScrolledReasoningUp = false;
  // null: kullanıcı dokunmadı; true/false: kendi seçtiği açıklık.
  var userOpenChoice = null;

  /** @param {string} tag
   * @param {string} className
   * @param {string} [text]
   * @returns {HTMLElement} */
  function make(tag, className, text) {
    var el = document.createElement(tag);
    el.className = className;
    if (text) el.textContent = text;
    return el;
  }

  function isAttached(el) {
    return !!el && el.isConnected === true;
  }

  /** @param {Element|null} el Varsa belgeden ayrılacak düğüm. */
  function detach(el) {
    if (el && el.parentNode) el.parentNode.removeChild(el);
  }

  function sanitizeRequestId(value) {
    if (value === null || value === undefined) return "";
    return String(value).trim();
  }

  function payloadMatchesActiveRequest(payload) {
    var payloadRequestId = sanitizeRequestId(payload && payload.requestId);
    if (state === "idle" && closedRequestId) return false;
    if (!payloadRequestId) return !requestId;
    if (!requestId) return payloadRequestId !== closedRequestId;
    return payloadRequestId === requestId;
  }

  function hasReasoning() {
    return reasoningBuffer.trim().length > 0;
  }

  // --- Süre ---------------------------------------------------------------

  function formatElapsed(ms) {
    var total = Math.max(0, Math.floor(ms / 1000));
    if (total < 1) return "";
    if (total < 60) return total + " sn";
    return Math.floor(total / 60) + " dk " + (total % 60) + " sn";
  }

  function tickTimer() {
    var holder = isAttached(block) ? block : statusRow;
    var el = holder && holder.querySelector(".reasoning-time");
    if (el && startedAt) el.textContent = formatElapsed(Date.now() - startedAt);
  }

  function startTimer() {
    stopTimer();
    timerId = setInterval(tickTimer, 1000);
  }

  function stopTimer() {
    if (timerId) clearInterval(timerId);
    timerId = null;
  }

  function buildTime() {
    // Her saniye değişen süre ekran okuyucuya duyurulmaz.
    var el = make("span", "reasoning-time");
    el.setAttribute("aria-hidden", "true");
    return el;
  }

  // --- Durum satırı ---------------------------------------------------------

  function getHost() {
    return document.getElementById("typing-animation-wrapper");
  }

  function buildStatusRow(text) {
    var row = make("div", "reasoning-status");
    row.setAttribute("role", "status");
    row.appendChild(make("span", "reasoning-status-text", text));
    row.appendChild(buildTime());
    return row;
  }

  /** @param {number} attempt Bekleme kabuğu için yapılan deneme sayısı. */
  function ensureStatusRow(attempt) {
    shellTimeoutId = null;
    if (state !== "preparing" || isAttached(statusRow)) return;
    var host = getHost();
    if (!host) {
      if (attempt >= SHELL_RETRY_LIMIT) return;
      shellTimeoutId = setTimeout(function () { ensureStatusRow(attempt + 1); }, SHELL_RETRY_MS);
      return;
    }
    // Kabuk kendi durum satırıyla geldiyse (görsel üretimi) ikinci satır eklenmez.
    if (host.querySelector(".reasoning-status")) {
      stopTimer();
      stopPhases();
      return;
    }
    statusRow = buildStatusRow(simulatedMode ? PHASES[phaseIndex] : LIVE_TITLE);
    (host.querySelector(".ai-message") || host).appendChild(statusRow);
    autoScrollOuter();
  }

  function advancePhase() {
    if (phaseIndex >= PHASES.length - 1) {
      stopPhases();
      return;
    }
    phaseIndex += 1;
    var text = statusRow && statusRow.querySelector(".reasoning-status-text");
    if (text) text.textContent = PHASES[phaseIndex];
  }

  function stopPhases() {
    if (phaseTimerId) clearInterval(phaseTimerId);
    phaseTimerId = null;
  }

  // --- Düşünce bloğu --------------------------------------------------------

  function buildBlock() {
    var el = make("details", "reasoning-block");
    el.setAttribute("data-live", "true");
    var singleLine = document.body.classList.contains(SINGLE_LINE_CLASS);
    el.open = userOpenChoice === null ? !singleLine : userOpenChoice;

    var summary = make("summary", "reasoning-summary");
    summary.setAttribute("aria-label", LIVE_TITLE);
    summary.appendChild(make("span", "reasoning-summary-text", LIVE_TITLE));
    // Önizleme okunabilir kalır, düğmenin adı akış boyunca sabittir.
    var liveLine = make("span", "reasoning-live-line");
    liveLine.appendChild(make("span", "reasoning-live-text"));
    summary.appendChild(liveLine);
    summary.appendChild(buildTime());
    var caret = make("span", "reasoning-summary-caret");
    caret.setAttribute("aria-hidden", "true");
    summary.appendChild(caret);
    // Tıklama, açıklık değişmeden önce gelir.
    summary.onfocus = function () { el.odakli = true; };
    summary.onblur = function (event) {
      if (event.relatedTarget || !event.target) el.odakli = false;
      else Promise.resolve().then(function () {
        if (isAttached(el) && !el.contains(document.activeElement)) el.odakli = false;
      });
    };
    summary.addEventListener("click", function () {
      if (block === el) userOpenChoice = !el.open;
    });

    var body = make("div", "reasoning-archive-body");
    body.appendChild(make("div", "reasoning-archive-text"));
    body.addEventListener("scroll", function () {
      if (block !== el) return;
      el.konum = body.scrollTop;
      userScrolledReasoningUp = body.scrollHeight - body.scrollTop - body.clientHeight >= 16;
    });

    el.appendChild(summary);
    el.appendChild(body);
    return el;
  }

  // Canlı işaretler kalkar; blok arşiv görünümüne geçer.
  function settleBlock(el) {
    el.removeAttribute("data-live");
    detach(el.querySelector(".reasoning-live-line"));
    detach(el.querySelector(".reasoning-time"));
    el.querySelector(".reasoning-summary").removeAttribute("aria-label");
    el.querySelector(".reasoning-summary-text").textContent = DONE_TITLE;
    el.open = userOpenChoice === true || (userOpenChoice === null && userScrolledReasoningUp);
  }

  function placeInHost() {
    var host = getHost();
    if (!host) return false;
    block = buildBlock();
    (host.querySelector(".ai-message") || host).appendChild(block);
    detach(statusRow);
    statusRow = null;
    return true;
  }

  function placeInBubble() {
    var wrapper = document.getElementById("message_wrapper_" + msgId);
    var content = wrapper && wrapper.querySelector(".message-content");
    if (!content) return false;
    var odak = block && (block.contains(document.activeElement) ||
      (block.odakli && document.activeElement === document.body));
    detach(block);
    // Akışsız yanıtta arşivi sunucu zaten çizmiştir; ikinci blok eklenmez.
    var existing = wrapper.querySelector(".reasoning-block");
    if (existing) {
      restoreArchive(existing, odak);
      cleanup();
      return false;
    }
    block = block || buildBlock();
    content.parentNode.insertBefore(block, content);
    settleBlock(block);
    if (odak) block.querySelector(".reasoning-summary").focus({ preventScroll: true });
    return true;
  }

  /** @param {HTMLElement} existing
   * @param {boolean} odak */
  function restoreArchive(existing, odak) {
    if (userOpenChoice !== null || userScrolledReasoningUp) existing.open = userOpenChoice !== false;
    var body = existing.querySelector(".reasoning-archive-body");
    if (body && block && userScrolledReasoningUp) body.scrollTop = block.konum;
    var summary = existing.querySelector(".reasoning-summary");
    if (odak && summary) summary.focus({ preventScroll: true });
  }

  /** @param {number} attempt Yerleştirme denemesi. */
  function placeBlock(attempt) {
    if (!hasReasoning()) return;
    cancelPlacement();
    if (!(msgId ? placeInBubble() : placeInHost())) {
      if (state !== "idle" && attempt < SHELL_RETRY_LIMIT) {
        shellTimeoutId = setTimeout(function () { placeBlock(attempt + 1); }, SHELL_RETRY_MS);
      } else if (state === "closing") cleanup();
      return;
    }
    block.querySelector(".reasoning-archive-text").textContent = reasoningBuffer.trimStart();
    updateLiveLine();
    autoScrollPanel(block);
    if (state === "closing") cleanup();
  }

  function updateLiveLine() {
    if (!msgId && userOpenChoice === null && !userScrolledReasoningUp) {
      block.open = !document.body.classList.contains(SINGLE_LINE_CLASS);
    }
    var el = block.querySelector(".reasoning-live-text");
    if (el) el.textContent = reasoningBuffer.slice(-LIVE_LINE_CHARS).trim();
  }

  function autoScrollPanel(panel) {
    var body = panel.querySelector(".reasoning-archive-body");
    if (body) body.scrollTop = userScrolledReasoningUp ? panel.konum : body.scrollHeight;
  }

  function autoScrollOuter() {
    // Kullanıcı yukarı kaymamışsa dış sohbeti alta ilerlet.
    if (typeof window.smartScrollToBottom === "function" && window.isNearBottom !== false) {
      window.smartScrollToBottom(false);
    }
  }

  // --- Yaşam döngüsü --------------------------------------------------------

  function cancelPlacement() {
    if (shellTimeoutId) clearTimeout(shellTimeoutId);
    shellTimeoutId = null;
  }

  /** Aynı metni yeniden yazmak kullanıcının seçimini siler.
   * @param {string} text Kalıcı düşünce metni. */
  function writeArchive(text) {
    var target = block.querySelector(".reasoning-archive-text");
    var shown = target.textContent;
    if (shown.trim() !== text.trim()) {
      target.textContent = text.trim();
      return;
    }
    // Yalnız sondaki boşluk silinir. Düğümler yerinde kaldığı için seçim korunur.
    for (var extra = shown.length - shown.trimEnd().length; extra > 0;) {
      var last = target.lastChild;
      var part = Math.min(extra, last.length);
      last.deleteData(last.length - part, part);
      if (!last.length) target.removeChild(last);
      extra -= part;
    }
  }

  function cleanup() {
    stopTimer();
    stopPhases();
    cancelPlacement();
    detach(statusRow);
    // Yanıtsız kalan blok kabukla birlikte kalkar; yanıttaki blok yerinde kalır.
    if (msgId && isAttached(block) && !block.querySelector(".reasoning-live-line")) {
      writeArchive(block.querySelector(".reasoning-archive-text").textContent);
    } else if (isAttached(block)) {
      if (block.contains(document.activeElement)) {
        var input = document.getElementById("user_input");
        if (input) input.focus();
      }
      detach(block);
    }
    statusRow = null;
    block = null;
    if (requestId) closedRequestId = requestId;
    requestId = null;
    msgId = null;
    reasoningBuffer = "";
    startedAt = null;
    finalized = false;
    simulatedMode = false;
    phaseIndex = 0;
    userScrolledReasoningUp = false;
    userOpenChoice = null;
    state = "idle";
  }

  function start(config) {
    var yeni = sanitizeRequestId(config && config.requestId);
    if (yeni && (yeni === requestId || yeni === closedRequestId)) return;
    // Eski balon son denemeden sonra çizilmiş olabilir. Yeni isteğe karıştırma.
    if (state === "closing") placeBlock(SHELL_RETRY_LIMIT);
    cleanup();
    state = "preparing";
    requestId = yeni;
    if (config && config.panel === false) return;
    simulatedMode = !!(config && config.simulated);
    startedAt = Date.now();
    startTimer();
    if (simulatedMode) phaseTimerId = setInterval(advancePhase, PHASE_INTERVAL_MS);
    ensureStatusRow(0);
  }

  function onReasoningDelta(payload) {
    if (!payload || !payloadMatchesActiveRequest(payload)) return;
    if (state === "closing" || finalized) return;
    var text = (payload.delta != null) ? String(payload.delta) : "";
    if (!(reasoningBuffer ? text : text.trim())) return;

    // Gerçek düşünce metni geldi: hazır aşamalar bırakılır.
    simulatedMode = false;
    stopPhases();
    if (!requestId) requestId = sanitizeRequestId(payload.requestId);
    if (state === "preparing") cancelPlacement();
    if (state !== "streaming") state = "live";

    reasoningBuffer += text;
    appendReasoning(text);
    autoScrollOuter();
  }

  /** @param {string} text Düşünce metninin yeni parçası. */
  function appendReasoning(text) {
    if (isAttached(block)) {
      block.querySelector(".reasoning-archive-text").appendChild(document.createTextNode(text));
      updateLiveLine();
      autoScrollPanel(block);
    } else {
      if (!shellTimeoutId) placeBlock(0);
    }
  }

  function onStreamStart(payload) {
    if (!payload || !payload.id || !payloadMatchesActiveRequest(payload)) return;
    if (msgId) return;
    cancelPlacement();
    stopTimer();
    stopPhases();
    detach(statusRow);
    statusRow = null;
    if (!requestId) requestId = sanitizeRequestId(payload.requestId);
    msgId = payload.id;
    state = "streaming";
    // Yanıt başlarken blok kapanır; kullanıcının açtığı blok açık kalır.
    placeBlock(0);
  }

  function finalize(payload) {
    if (!payload || !msgId || payload.id !== msgId || !payloadMatchesActiveRequest(payload)) return;
    // İlk sonlandırma kalıcıdır. Yinelenen olay arşivi değiştiremez.
    if (finalized) return;
    finalized = true;
    if (typeof payload.reasoningTrace === "string") reasoningBuffer = payload.reasoningTrace;
    if (!isAttached(block) || block.querySelector(".reasoning-live-line")) placeBlock(0);
    else writeArchive(reasoningBuffer);
  }

  function onResetChatState() {
    if (msgId && hasReasoning() && shellTimeoutId) {
      state = "closing";
      return;
    }
    cleanup();
  }

  function isActive() {
    return state !== "idle";
  }

  function getState() {
    return state;
  }

  window.PremiumReasoning = {
    __initialized: true,
    start: start,
    onStreamStart: onStreamStart,
    finalize: finalize,
    onResetChatState: onResetChatState,
    onReasoningDelta: onReasoningDelta,
    isActive: isActive,
    getState: getState
  };

  function registerHandlers() {
    if (typeof Shiny === "undefined" || !Shiny.addCustomMessageHandler) {
      setTimeout(registerHandlers, 40);
      return;
    }
    Shiny.addCustomMessageHandler("premiumReasoningStart", function (config) {
      try { start(config || {}); } catch (e) { console && console.warn && console.warn("[PRC] start", e); }
    });
    Shiny.addCustomMessageHandler("premiumReasoningStreamStart", function (payload) {
      try { onStreamStart(payload || {}); } catch (e) { console && console.warn && console.warn("[PRC] streamStart", e); }
    });
    Shiny.addCustomMessageHandler("streamingReasoningDelta", function (payload) {
      try { onReasoningDelta(payload || {}); } catch (e) { console && console.warn && console.warn("[PRC] reasoningDelta", e); }
    });
  }
  registerHandlers();

  if (typeof $ !== "undefined") {
    $(document).on("shiny:disconnected", cleanup);
  }
})();
