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

test_that("yüklü oturum yalnız sahibi ve geri yüklenen proje eşleşince çalıştırma denetimine geçer", {
  skip_if_not_installed("shiny")
  suppressMessages(library(shiny))
  ortam <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "module_claude_code.R"),
         local = ortam, encoding = "UTF-8")
  ortam$SSO_ENABLED <- FALSE
  ortam$claude_code_config <- list(timeout_seconds = 30L)
  ortam$cc_create_dir_refresh_guard <- function() list()
  ortam$cc_bind_server_setup <- function(...) {
    list(ensure_ready_user_id = function(...) list(ok = TRUE, user_id = 7L))
  }
  ortam$claudeCodePluginsServer <- ortam$create_akis_yardimcilari <- function(...) list()
  ortam$cc_bind_claude_code_stream_polling <- ortam$cc_create_workbench_session_api <- function(...) list()
  ortam$cc_next_run_request_id <- function() "deneme"
  ortam$cc_mark_active_run <- function(...) NULL
  ortam$cc_abort_run_before_streaming <- function(rv, ...) rv$is_running <- FALSE
  ortam$cc_send_run_blocked_message <- function(session, ns, message) session$userData$durum <- message
  ortam$cc_resolve_runtime_api_key <- function(session) {
    list(ok = FALSE, message = "Anahtar doğrulamasına ulaştı")
  }

  shiny::testServer(ortam$claudeCodeServer, args = list(current_user_id = function() 7L), {
    rv$cli_path_resolved <- "yolac"
    rv$claude_session_loaded <- TRUE
    rv$claude_session_owner_id <- 7L
    session$setInputs(prompt_value = "örnek çalışma", workdir = "C:/B", run_command = 1)
    expect_match(session$userData$durum, "Kayıtlı proje")

    rv$claude_session_workdir <- "C:/A"
    session$userData$durum <- ""
    session$setInputs(run_command = 2)
    expect_match(session$userData$durum, "Kayıtlı proje")

    session$userData$durum <- ""
    rv$claude_session_owner_id <- 8L
    session$setInputs(workdir = "C:/A", run_command = 3)
    expect_match(session$userData$durum, "Kayıtlı proje")

    session$userData$durum <- ""
    rv$claude_session_owner_id <- 7L
    session$setInputs(run_command = 4)
    expect_match(session$userData$durum, "Anahtar doğrulamasına ulaştı")
  })
})
