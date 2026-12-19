# ==============================================================================
# Dosya Yolu: tests/testthat/test-bilge-yolac-mesaj-eylemleri-davranisi.R
# Açıklama: Bilge Yolaç transkriptindeki mesaj eylemleri (Düzenle, Kopyala,
#           Yeniden çalıştır) ve açık temada kod yüzeyinin açık kalması.
#           İstemci davranışı gerçek claude_code.js ile Node üzerinde sınanır;
#           eylemler yeni bir Shiny girdisi açmaz, mevcut Çalıştır düğmesini
#           ve ortak pano yardımcısını kullanır.
# ==============================================================================

.mesaj_eylemi_metin <- function(...) {
  paste(readLines(file.path(resolve_repo_root_for_tests(), ...), encoding = "UTF-8", warn = FALSE),
        collapse = "\n")
}

test_that("mesaj eylemleri istemci davranışı gerçek JavaScript ile korunur", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  betik <- file.path(resolve_repo_root_for_tests(), "tests", "scripts",
                     "bilge_yolac_mesaj_eylemleri_regressions.js")
  cikti <- withr::with_envvar(c(NODE_OPTIONS = NA), suppressWarnings(
    system2(node, shQuote(betik), stdout = TRUE, stderr = TRUE, timeout = 120)))
  durum <- attr(cikti, "status") %||% 0L
  expect_identical(as.integer(durum), 0L, info = paste(cikti, collapse = "\n"))
  expect_true(any(grepl("bilge_yolac_mesaj_eylemleri_regressions: OK", cikti, fixed = TRUE)))
})

test_that("akış biten yanıt da eylem çubuğunu alır ve yeni Shiny girdisi açılmaz", {
  akis <- .mesaj_eylemi_metin("www", "js", "claude_code_streaming.js")
  ana <- .mesaj_eylemi_metin("www", "js", "claude_code.js")

  expect_true(grepl("mcc.eylemCubugu('assistant')", akis, fixed = TRUE))
  expect_true(grepl("!streamingMsg.querySelector('.cc-message-actions')", akis, fixed = TRUE))
  # Eylemler mevcut Çalıştır düğmesini ve ortak pano yardımcısını kullanır.
  eylem_blogu <- sub("(?s).*Mesaj eylemleri: kopyala", "", ana, perl = TRUE)
  eylem_blogu <- sub("(?s)PROMPT DEĞER OKUMA.*", "", eylem_blogu, perl = TRUE)
  expect_true(grepl("calistir.click()", eylem_blogu, fixed = TRUE))
  expect_true(grepl("window.copyMessageContent(btn", eylem_blogu, fixed = TRUE))
  expect_false(grepl("Shiny.setInputValue", eylem_blogu, fixed = TRUE))
})

test_that("açık temada kod blokları ve örnek kod kutuları açık yüzeydedir", {
  belirtecler <- .mesaj_eylemi_metin("www", "css", "theme_tokens.css")
  acik_tema <- sub('(?s).*?html\\[data-theme="light"\\] \\{', "", belirtecler, perl = TRUE)
  kod_zemini <- regmatches(acik_tema, regexpr("--color-code-bg: oklch\\(([0-9.]+)%", acik_tema))
  expect_length(kod_zemini, 1L)
  aciklik <- as.numeric(sub(".*oklch\\(([0-9.]+)%", "\\1", kod_zemini))
  expect_gt(aciklik, 90)

  acik_cekirdek <- .mesaj_eylemi_metin("www", "css", "theme_light_core.css")
  expect_false(grepl("#0f1e3d", acik_cekirdek, fixed = TRUE))
  expect_true(grepl(
    'html[data-theme="light"] code {\n  background: var(--color-code-bg) !important;',
    acik_cekirdek, fixed = TRUE
  ))

  # Bilge Yolaç kod kutusu sabit açık metin rengi taşımaz.
  cc_css <- .mesaj_eylemi_metin("www", "css", "claude_code.css")
  expect_false(grepl("#d6e0f5", cc_css, fixed = TRUE))
  expect_true(grepl("color: var(--color-code-fg);", cc_css, fixed = TRUE))
})
