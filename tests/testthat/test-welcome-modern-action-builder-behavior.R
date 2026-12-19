# ==============================================================================
# Dosya Yolu: tests/testthat/test-welcome-modern-action-builder-behavior.R
# Açıklama: R/welcome_screen_modern.R create_modern_welcome_action() hızlı işlem
#           buton inşacısının davranışsal testleri. data-action-id/model,
#           _handleQuickAction bağlama, ikon, başlık ve açıklama doğrulanır.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.wma_env <- new.env(parent = globalenv())
source(
  file.path(resolve_repo_root_for_tests(), "R", "welcome_screen_modern.R"),
  encoding = "UTF-8", local = .wma_env
)

.wma_action <- function() {
  list(
    id = "excel_analysis",
    title = "Excel Analizi",
    description = "Excel dosyalarını analiz et",
    model_value = "model-x",
    icon_name = "table"
  )
}

test_that("create_modern_welcome_action quick-action veri özniteliklerini ve onclick'i bağlar", {
  skip_if_not_installed("shiny")
  html <- paste(as.character(.wma_env$create_modern_welcome_action(.wma_action())), collapse = "")

  expect_true(grepl('data-action-id="excel_analysis"', html, fixed = TRUE))
  expect_true(grepl('data-action-model="model-x"', html, fixed = TRUE))
  expect_true(grepl("_handleQuickAction", html, fixed = TRUE))
})

test_that("create_modern_welcome_action başlık, açıklama (title) ve ikonu yerleştirir", {
  skip_if_not_installed("shiny")
  html <- paste(as.character(.wma_env$create_modern_welcome_action(.wma_action())), collapse = "")

  expect_true(grepl("Excel Analizi", html, fixed = TRUE))
  # Açıklama satır içinde görünür ve title ipucunda da yer alır.
  expect_true(grepl('class="modern-welcome-action-desc">Excel dosyalarını analiz et', html, fixed = TRUE))
  expect_true(grepl('title="Excel dosyalarını analiz et"', html, fixed = TRUE))
  # İkon FontAwesome sınıfı olarak gelir.
  expect_true(grepl("fa-table", html, fixed = TRUE))
})

test_that("create_modern_welcome_action renk değişkeni ve satır içi stil taşımaz", {
  skip_if_not_installed("shiny")
  html <- paste(as.character(.wma_env$create_modern_welcome_action(.wma_action())), collapse = "")
  expect_false(grepl("--theme-r", html, fixed = TRUE))
  expect_false(grepl("style=", html, fixed = TRUE))
  expect_true(grepl('type="button"', html, fixed = TRUE))
})
