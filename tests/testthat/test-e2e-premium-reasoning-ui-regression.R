# ==============================================================================
# Dosya Yolu: tests/testthat/test-e2e-premium-reasoning-ui-regression.R
# Açıklama: Düşünce akışının sunucu ile istemci arasındaki bağlantı sözleşmesi.
#           Yarış durumları ve yaşam döngüsü gerçek JavaScript ile
#           test-dusunce-akisi-gorunumu-davranisi.R içinde sınanır.
# ==============================================================================

.find_e2e_reasoning_repo_root <- function() {
  candidates <- unique(normalizePath(
    c(
      getwd(),
      file.path(getwd(), ".."),
      file.path(getwd(), "..", "..")
    ),
    winslash = "/",
    mustWork = FALSE
  ))

  for (candidate in candidates) {
    if (file.exists(file.path(candidate, "app.R")) &&
        dir.exists(file.path(candidate, "tests", "testthat"))) {
      return(candidate)
    }
  }

  stop("Reasoning E2E test repo kökünü bulamadı. Testi repo kökünden çalıştırın.", call. = FALSE)
}

repo_root_reasoning_e2e <- .find_e2e_reasoning_repo_root()

if (!exists("resolve_repo_root_for_tests", envir = globalenv(), inherits = FALSE)) {
  source(
    file.path(repo_root_reasoning_e2e, "tests", "testthat", "helper_bootstrap.R"),
    encoding = "UTF-8",
    local = globalenv()
  )
}

repo_root_reasoning_e2e <- resolve_repo_root_for_tests()

.e2e_reasoning_read_ascii_contract <- function(...) {
  path <- file.path(repo_root_reasoning_e2e, ...)
  if (!file.exists(path)) {
    stop(sprintf("Beklenen dosya bulunamadı: %s", path), call. = FALSE)
  }

  size <- suppressWarnings(file.info(path)$size[1])
  if (is.na(size) || size <= 0) {
    return("")
  }

  con <- file(path, open = "rb")
  on.exit(close(con), add = TRUE)

  raw_data <- readBin(con, what = "raw", n = size)

  # JS/R dosyalarındaki Türkçe yorumlar Windows VM'de native encoding kaynaklı
  # uyarı üretmesin diye bu test yalnızca ASCII sözleşme token'larını arar.
  raw_data[raw_data == as.raw(0L)] <- as.raw(0x20)
  raw_data[as.integer(raw_data) > 127L] <- as.raw(0x20)

  txt <- rawToChar(raw_data)
  Encoding(txt) <- "UTF-8"
  txt
}

.e2e_reasoning_expect_tokens <- function(text, tokens, label) {
  found <- vapply(
    tokens,
    function(token) {
      isTRUE(grepl(token, text, fixed = TRUE, useBytes = TRUE))
    },
    logical(1)
  )

  expect_true(
    all(found),
    info = paste(label, paste(tokens[!found], collapse = ", "))
  )
}

test_that("premium reasoning JS and true streaming server contracts remain wired", {
  reasoning_js <- .e2e_reasoning_read_ascii_contract("www", "js", "premium_reasoning.js")
  streaming_js <- .e2e_reasoning_read_ascii_contract("www", "js", "streaming_manager.js")
  true_streaming_r <- .e2e_reasoning_read_ascii_contract("R", "server_handler_true_streaming.R")

  .e2e_reasoning_expect_tokens(
    reasoning_js,
    c(
      "window.PremiumReasoning",
      "start: start",
      "onStreamStart: onStreamStart",
      "onResetChatState: onResetChatState",
      "onReasoningDelta: onReasoningDelta",
      "simulatedMode",
      "Shiny.addCustomMessageHandler(\"streamingReasoningDelta\""
    ),
    "premium_reasoning.js sozlesmesi eksik:"
  )

  .e2e_reasoning_expect_tokens(
    streaming_js,
    c(
      "messageDiv.__streamingState",
      "streamingDelta",
      "finalizeStreamingMessage",
      "state.accumulatedText += delta",
      "messageDiv.innerHTML = data.html"
    ),
    "streaming_manager.js sozlesmesi eksik:"
  )

  .e2e_reasoning_expect_tokens(
    true_streaming_r,
    c(
      "stream_env$accumulated_reasoning",
      "stream_env$finalized",
      "premiumReasoningStreamStart",
      "streamingReasoningDelta",
      "finalizeStreamingMessage",
      "reasoning_content",
      "reasoning_trace_value"
    ),
    "server_handler_true_streaming.R reasoning/streaming sozlesmesi eksik:"
  )
})