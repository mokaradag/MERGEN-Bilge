# ==============================================================================
# Dosya Yolu: tests/testthat/test-claude-code-plugins-ui-behavior.R
# Açıklama: R/module_claude_code_plugins.R claudeCodePluginsUI() eklenti paneli
#           ve komut kutusundaki bağlam çipinin davranışsal testleri. Panel
#           komut kutusunun üstünde açılan, varsayılan olarak KAPALI bir
#           açılır paneldir; sayaç rozeti çipin içindedir ve sunucunun
#           gönderdiği rozet kimliğiyle eşleşir.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.ccp_env <- new.env(parent = globalenv())
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_claude_code_plugins.R"),
  encoding = "UTF-8", local = .ccp_env
)
# Çip yardımcısı çalışma alanı UI dosyasında tanımlıdır (yalnız fonksiyon tanımları).
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_claude_code_ui.R"),
  encoding = "UTF-8", local = .ccp_env
)

.ccp_ui_html <- function() {
  paste(as.character(.ccp_env$claudeCodePluginsUI(shiny::NS("cc"))), collapse = "")
}

.ccp_read_text <- function(...) {
  paste(readLines(file.path(resolve_repo_root_for_tests(), ...), encoding = "UTF-8", warn = FALSE),
        collapse = "\n")
}

test_that("claudeCodePluginsUI varsayılan olarak kapalı, erişilebilir bir açılır panel üretir", {
  skip_if_not_installed("shiny")
  html <- .ccp_ui_html()
  expect_true(grepl('id="cc-plugins_wrapper"', html, fixed = TRUE))
  expect_true(grepl("cc-popover cc-plugins-popover", html, fixed = TRUE))
  expect_true(grepl('role="dialog"', html, fixed = TRUE))
  expect_true(grepl('aria-label="Eklentiler"', html, fixed = TRUE))
  # Açık durum sınıfı yalnız istemcide, çip tıklanınca eklenir.
  expect_false(grepl("cc-popover-open", html, fixed = TRUE))
})

test_that("claudeCodePluginsUI Türkçe başlık, etiketli yenile düğmesi ve uiOutput üretir", {
  skip_if_not_installed("shiny")
  html <- .ccp_ui_html()
  expect_true(grepl("Yerel Eklentiler", html, fixed = TRUE))
  expect_true(grepl("refresh_plugins", html, fixed = TRUE))
  expect_true(grepl('aria-label="Eklenti listesini yenile"', html, fixed = TRUE))
  expect_true(grepl("local_plugins_ui", html, fixed = TRUE))
})

test_that("bağlam çipi paneline bağlanır ve kapalı durumu ekran okuyucuya bildirir", {
  skip_if_not_installed("shiny")
  cip <- .ccp_env$cc_context_chip(
    "cc-plugins_wrapper", "plugins", "puzzle-piece", "Eklentiler", "Eklentiler",
    rozet = shiny::tags$span(id = "cc-plugins_count_badge", class = "cc-plugins-count-badge cc-hidden")
  )
  html <- paste(as.character(cip), collapse = "")
  expect_true(grepl('type="button"', html, fixed = TRUE))
  expect_true(grepl('data-cc-popover="cc-plugins_wrapper"', html, fixed = TRUE))
  expect_true(grepl('aria-controls="cc-plugins_wrapper"', html, fixed = TRUE))
  expect_true(grepl('aria-expanded="false"', html, fixed = TRUE))
  expect_true(grepl('aria-haspopup="dialog"', html, fixed = TRUE))
  expect_true(grepl('id="cc-plugins_count_badge"', html, fixed = TRUE))
})

test_that("sayaç rozeti kimliği sunucu mesajıyla ve çiple aynıdır", {
  ui_metin <- .ccp_read_text("R", "module_claude_code_ui.R")
  sunucu_metin <- .ccp_read_text("R", "module_claude_code_plugins.R")
  # Sunucu badgeId = ns("plugins_count_badge") gönderir; rozet çipin içindedir.
  expect_true(grepl('badgeId = ns("plugins_count_badge")', sunucu_metin, fixed = TRUE))
  expect_true(grepl('id = ns("plugins_count_badge")', ui_metin, fixed = TRUE))
  expect_true(grepl('ns("plugins_wrapper"), "plugins"', ui_metin, fixed = TRUE))
})

test_that("panel betiği açma/kapama, Escape ve aria-expanded eşlemesini yönetir", {
  js <- .ccp_read_text("www", "js", "claude_code_plugins.js")
  expect_true(grepl("cc-popover-open", js, fixed = TRUE))
  expect_true(grepl("aria-expanded", js, fixed = TRUE))
  expect_true(grepl("'Escape'", js, fixed = TRUE))
  expect_true(grepl("cc-plugins-update-count", js, fixed = TRUE))
})
