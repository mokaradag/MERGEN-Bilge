# ==============================================================================
# Dosya Yolu: tests/testthat/test-welcome-modern-builders-behavior.R
# Açıklama: R/welcome_screen_modern.R saf UI oluşturucularının davranışsal
#           testleri: selamlama metni, create_modern_preview_button ve sade
#           karşılama iskeleti. Üretilen HTML yapısı, veri öznitelikleri ve
#           Türkçe metin doğrulanır.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.wm_env <- new.env(parent = globalenv())
source(
  file.path(resolve_repo_root_for_tests(), "R", "welcome_screen_modern.R"),
  encoding = "UTF-8",
  local = .wm_env
)

test_that("mergen_welcome_greeting İstanbul saatine göre selamlar ve adı ekler", {
  saat <- function(h) as.POSIXct(sprintf("2026-12-19 %02d:30:00", h), tz = "Europe/Istanbul")
  expect_identical(.wm_env$mergen_welcome_greeting("Ayşe", saat(8)), "Günaydın, Ayşe")
  expect_identical(.wm_env$mergen_welcome_greeting("Ayşe", saat(14)), "İyi günler, Ayşe")
  expect_identical(.wm_env$mergen_welcome_greeting("Ayşe", saat(19)), "İyi akşamlar, Ayşe")
  expect_identical(.wm_env$mergen_welcome_greeting("", saat(2)), "İyi geceler")
})

test_that("createModernWelcomeScreen sade iskeleti üretir; video, nöral ve yazı animasyonu yoktur", {
  skip_if_not_installed("shiny")
  .wm_env$mb_hept_contour <- function(...) tags$span(class = "mb-hept")
  .wm_env$mb_brand_mark_svg <- function() tags$svg(class = "mb-brand-mark-svg")
  eylemler <- list(list(id = "genel", title = "Genel söyleşi", description = "Serbest soru",
                        icon_name = "comments", model_value = "m1"))
  html <- paste(as.character(.wm_env$createModernWelcomeScreen(list(), eylemler, "Ayşe")), collapse = "\n")

  expect_true(grepl("modern-welcome-greeting", html, fixed = TRUE))
  expect_true(grepl("Ayşe", html, fixed = TRUE))
  expect_true(grepl('aria-label="Hızlı başlangıç"', html, fixed = TRUE))
  expect_true(grepl("modern-welcome-recent-slot", html, fixed = TRUE))
  expect_true(grepl("modern-welcome-motif", html, fixed = TRUE))
  for (eski in c("modern-welcome-video", "neural-canvas", "dynamic-greeting-text",
                 "modern-tooltip", "modern-welcome-card")) {
    expect_false(grepl(eski, html, fixed = TRUE), info = eski)
  }
})

test_that("create_modern_preview_button sohbet id'si, yükleme tetikleyici ve başlığı içerir", {
  skip_if_not_installed("shiny")

  html <- paste(as.character(.wm_env$create_modern_preview_button(
    list(id = "c42", title = "Önceki Söyleşi Başlığı")
  )), collapse = "\n")

  expect_true(grepl("modern-welcome-preview-btn", html, fixed = TRUE))
  expect_true(grepl("data-chat-id=\"c42\"", html, fixed = TRUE))
  # Tıklama Shiny welcome_load_chat_id girdisini tetiklemeli.
  expect_true(grepl("welcome_load_chat_id", html, fixed = TRUE))
  expect_true(grepl("Önceki Söyleşi Başlığı", html, fixed = TRUE))
})

test_that("Son Konuşmalar ODBC duvar saati ile yerel anı aynı saat düzleminde sıralar ve İstanbul tarihini gösterir", {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  kok <- resolve_repo_root_for_tests()
  sys.source(file.path(kok, "R", "helpers_chat_message_formatting.R"), envir = env, keep.source = FALSE)
  sys.source(file.path(kok, "R", "welcome_screen_modern.R"), envir = env, keep.source = FALSE)
  for (tz in c("UTC", "Europe/Istanbul")) withr::with_envvar(c(TZ = tz), {
    # DB: İstanbul 12:00 (sürücü UTC etiketiyle döndürür) = 09:00Z.
    db <- as.POSIXct("2026-11-20 12:00:00", tz = "UTC")
    # Yerel: gerçek an 10:00Z (İstanbul 13:00) -> daha yeni.
    yerel <- structure(as.numeric(as.POSIXct("2026-11-20 10:00:00", tz = "UTC")), class = c("POSIXct", "POSIXt"))
    gece <- yerel + 12 * 3600  # 22:00 UTC, İstanbul ertesi gün 01:00
    attr(gece, "tzone") <- NULL
    sohbetler <- list(
      "db" = list(title = "DB", last_message_timestamp = db),
      "yerel" = list(title = "Yerel", last_message_timestamp = yerel),
      "eksik" = list(title = "Eksik", last_message_timestamp = NA, timestamp = "2026-11-19 08:00:00"),
      "gece" = list(title = "Gece", last_message_timestamp = gece)
    )
    ogeler <- env$mergen_welcome_recent_items(sohbetler)
    expect_identical(vapply(ogeler, function(x) x$id, character(1)), c("gece", "yerel", "db"), info = tz)
    expect_identical(ogeler[[1]]$time, "21.11.2026", info = tz)
    sohbetler$eksik$timestamp <- "2026-11-22 08:00:00"
    gorunen <- env$mergen_welcome_recent_items(sohbetler)
    expect_identical(gorunen[[1]]$id, "eksik", info = tz)
    expect_identical(gorunen[[1]]$time, "22.11.2026", info = tz)
  })
})
