# ==============================================================================
# Dosya Yolu: tests/testthat/test-admin-hata-badges-behavior.R
# Açıklama: R/helpers_admin_hata_detail_runtime.R durum/öncelik hücresi
#           yardımcısının davranışsal testleri: admin_ha_badge_html dolu rozet
#           yerine tema değişkenli renk noktası + kaçırılmış etiket üretir;
#           bilinmeyen değer nötr renk ve değerin kendisiyle gösterilir.
# ==============================================================================

testthat::local_edition(3)

.adb_env <- new.env(parent = globalenv())
.adb_env$JS <- htmlwidgets::JS
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_analytics.R"),
  encoding = "UTF-8",
  local = .adb_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_hata_detail_runtime.R"),
  encoding = "UTF-8",
  local = .adb_env
)

test_that("admin_ha_badge_html bilinen değer için tema rengi noktalı etiket üretir", {
  html <- .adb_env$admin_ha_badge_html(
    "kritik",
    colors = c(kritik = "var(--chart-ramp-4)", dusuk = "var(--chart-ramp-1)"),
    labels = c(kritik = "Kritik", dusuk = "Düşük")
  )
  expect_true(grepl('class="admin-nokta-etiket"', html, fixed = TRUE))
  expect_true(grepl("--nokta: var(--chart-ramp-4);", html, fixed = TRUE))
  expect_true(grepl(">Kritik<", html, fixed = TRUE))
  # Sabit onaltılık renk ve dolu rozet stili kalmaz
  expect_false(grepl("#[0-9a-fA-F]{6}", html))
  expect_false(grepl("background:", html, fixed = TRUE))
})

test_that("admin_ha_badge_html bilinmeyen değer için nötr renk ve değerin kendisini kullanır", {
  html <- .adb_env$admin_ha_badge_html(
    "tanimsiz",
    colors = c(kritik = "var(--chart-ramp-4)"),
    labels = c(kritik = "Kritik")
  )
  expect_true(grepl("--nokta: var(--chart-other);", html, fixed = TRUE))
  expect_true(grepl(">tanimsiz<", html, fixed = TRUE))
})

test_that("admin_ha_badge_html etiket metnini HTML olarak kaçırır", {
  html <- .adb_env$admin_ha_badge_html(
    "<b>x</b>",
    colors = c(kritik = "var(--chart-ramp-4)"),
    labels = c(kritik = "Kritik")
  )
  expect_true(grepl("&lt;b&gt;x&lt;/b&gt;", html, fixed = TRUE))
  expect_false(grepl("<b>", html, fixed = TRUE))
})
