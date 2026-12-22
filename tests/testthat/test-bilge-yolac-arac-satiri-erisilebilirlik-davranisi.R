# ==============================================================================
# Dosya Yolu: tests/testthat/test-bilge-yolac-arac-satiri-erisilebilirlik-davranisi.R
# Açıklama: Bilge Yolaç transkriptindeki araç satırlarının klavye ile
#           kullanılabilirliği ve uyarı kutusunun tema belirteçlerine
#           taşınması. Araç başlıkları ve bölüm düğmeleri role="button" ve
#           tabindex taşır; claude_code.js Enter/Boşluk ile tıklamayı tetikler.
#           Yazma uyarısı satır içi sabit renk taşımaz (açık temada 1.8:1
#           kontrastla okunmuyordu).
# ==============================================================================

.arac_satiri_ortami <- function() {
  ortam <- new.env(parent = globalenv())
  ortam$`%||%` <- function(x, y) if (is.null(x)) y else x
  ortam$log_info <- function(...) invisible(NULL)
  ortam$log_warn <- function(...) invisible(NULL)
  ortam$log_error <- function(...) invisible(NULL)
  ortam$CLAUDE_CODE_LOG_PREFIX <- "[TEST]"
  ortam$claude_code_streaming_config <- list(
    poll_interval_ms = 200L,
    file_preview_lines = 10L,
    result_truncate_chars = 1000L,
    shell_visible_default = TRUE
  )
  # Araç türü tespiti (detect_tool_type) akış yardımcılarındadır.
  for (dosya in c("helpers_claude_code_formatters.R", "helpers_claude_code_streaming.R")) {
    source(
      file.path(resolve_repo_root_for_tests(), "R", dosya),
      encoding = "UTF-8", local = ortam
    )
  }
  ortam
}

.arac_satiri_metin <- function(...) {
  paste(readLines(file.path(resolve_repo_root_for_tests(), ...), encoding = "UTF-8", warn = FALSE),
        collapse = "\n")
}

test_that("tamamlanan araç bölümü klavyeyle erişilebilir başlık ve düğmeler üretir", {
  ortam <- .arac_satiri_ortami()
  html <- ortam$format_tool_uses_html_enhanced(list(
    list(id = "t1", name = "Bash", input = list(command = "ls -la"), result = "çğıİöşü.csv")
  ))

  expect_true(grepl('<div class="cc-tool-header" role="button" tabindex="0" aria-expanded="true">', html, fixed = TRUE))
  expect_true(grepl('class="cc-tool-toggle-all" role="button" tabindex="0"', html, fixed = TRUE))
  expect_true(grepl('aria-label="Tüm araç sonuçlarını gizle/göster"', html, fixed = TRUE))
  expect_true(grepl('class="cc-shell-visibility-toggle" role="button" tabindex="0"', html, fixed = TRUE))
  expect_true(grepl('aria-label="Kabuk komutlarını gizle/göster"', html, fixed = TRUE))
  # Türkçe sonuç metni bozulmadan taşınır.
  expect_true(grepl("çğıİöşü.csv", html, fixed = TRUE))
})

test_that("canlı araç satırı da klavye ile açılıp kapanabilir", {
  ortam <- .arac_satiri_ortami()
  html <- ortam$format_live_tool_use_html(list(
    arac_turu = "bash", arac_adi = "Bash", komut = "ls -la input", arac_id = "c1"
  ))
  expect_true(grepl('<div class="cc-tool-header" role="button" tabindex="0" aria-expanded="true">', html, fixed = TRUE))
})

test_that("akış betiği bölüm düğmelerini erişilebilir üretir, ana betik Enter/Boşluk ile tetikler", {
  akis_js <- .arac_satiri_metin("www", "js", "claude_code_streaming.js")
  ana_js <- .arac_satiri_metin("www", "js", "claude_code.js")

  expect_true(grepl('cc-tool-toggle-all" role="button" tabindex="0"', akis_js, fixed = TRUE))
  expect_true(grepl('cc-shell-visibility-toggle" role="button" tabindex="0"', akis_js, fixed = TRUE))
  expect_true(grepl(".cc-tool-section [role=\"button\"]", ana_js, fixed = TRUE))
  expect_true(grepl("e.key === 'Enter' || e.key === ' '", ana_js, fixed = TRUE))
})

test_that("yazma uyarısı satır içi sabit renk taşımaz, rengi tema belirtecinden alır", {
  kaynak <- .arac_satiri_metin("R", "helpers_claude_code_run_completion.R")
  govde <- regmatches(
    kaynak,
    regexpr("\\.cc_missing_tool_warning_html <- function[\\s\\S]*?\\n}\\n", kaynak, perl = TRUE)
  )
  expect_length(govde, 1L)
  expect_true(grepl('class="cc-tool-warning" role="note"', govde, fixed = TRUE))
  expect_false(grepl("style=", govde, fixed = TRUE))
  expect_false(grepl("#FFB74D", govde, fixed = TRUE))

  css <- .arac_satiri_metin("www", "css", "claude_code.css")
  expect_true(grepl(".cc-tool-warning {", css, fixed = TRUE))
  expect_true(grepl("var(--color-warning-ink)", css, fixed = TRUE))
})


test_that("sonucu olmayan araç başlığı boş bir açma düğmesi sunmaz", {
  ortam <- .arac_satiri_ortami()
  html <- ortam$format_tool_uses_html_enhanced(list(
    list(id = "t2", name = "Bash", input = list(command = "ls"))
  ))
  expect_true(grepl('<div class="cc-tool-header">', html, fixed = TRUE))
  expect_false(grepl('class="cc-tool-header" role="button"', html, fixed = TRUE))
  expect_false(grepl("cc-tool-toggle-icon", html, fixed = TRUE))
  expect_false(grepl("cc-tool-toggle-all", html, fixed = TRUE))
  expect_true(grepl('data-tool-id="t2"', html, fixed = TRUE))
})
