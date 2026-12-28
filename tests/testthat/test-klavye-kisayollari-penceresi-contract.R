# ==============================================================================
# Dosya Yolu: tests/testthat/test-klavye-kisayollari-penceresi-contract.R
# Açıklama:   Klavye kısayolları penceresi (Ctrl + /) sözleşmesi. Listelenen
#             tuşlar input_handlers.js içindeki gerçek kısayollarla aynı olmalı;
#             pencere satır içi stil, satır içi olay işleyici ve eski renk
#             değişkenleri taşımamalı, erişilebilir iletişim kutusu olmalıdır.
# ==============================================================================

.kisayol_metni <- function(rel) {
  root <- repo_root_for_tests
  paste(readLines(file.path(root, rel), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
}

test_that("kısayol penceresi gerçek Ctrl + Alt tuşlarını listeler", {
  js <- .kisayol_metni("www/js/shortcuts_manager.js")
  girdi <- .kisayol_metni("www/js/input_handlers.js")

  # input_handlers yeni söyleşi ve dosya yükleme için Ctrl + Alt bekler.
  expect_true(grepl("e.ctrlKey && e.altKey && !e.shiftKey && !e.metaKey && key === 'n'", girdi, fixed = TRUE))
  expect_true(grepl("e.ctrlKey && e.altKey && !e.shiftKey && !e.metaKey && key === 'u'", girdi, fixed = TRUE))

  expect_true(grepl("'Ctrl + Alt + N'", js, fixed = TRUE))
  expect_true(grepl("'Ctrl + Alt + U'", js, fixed = TRUE))
  expect_false(grepl("Ctrl + N<", js, fixed = TRUE))
  expect_false(grepl("Ctrl + U<", js, fixed = TRUE))
})

test_that("kısayol penceresi satır içi stil ve olay işleyici taşımaz", {
  js <- .kisayol_metni("www/js/shortcuts_manager.js")

  expect_false(grepl("style=", js, fixed = TRUE))
  expect_false(grepl("onclick=", js, fixed = TRUE))
  expect_false(grepl("--background-light", js, fixed = TRUE))
  expect_false(grepl("--primary-color", js, fixed = TRUE))
  expect_true(grepl('role="dialog"', js, fixed = TRUE))
  expect_true(grepl('aria-modal="true"', js, fixed = TRUE))
  expect_true(grepl("aria-labelledby=", js, fixed = TRUE))
})

test_that("kısayol penceresi görünümü tema belirteçlerinden gelir", {
  css <- .kisayol_metni("www/css/modals_custom.css")
  kural <- regmatches(css, regexpr("\\.shortcuts-modal \\{[^}]*\\}", css))

  expect_length(kural, 1L)
  expect_true(grepl("var(--color-surface)", kural, fixed = TRUE))
  expect_true(grepl("var(--color-border)", kural, fixed = TRUE))
  expect_false(grepl("--background-dark", css, fixed = TRUE))
  expect_false(grepl("--text-secondary", css, fixed = TRUE))
})
