# ==============================================================================
# Dosya Yolu: tests/testthat/test-admin-bilge-yolac-outputs-behavior.R
# Açıklama: Bilge Yolaç yönetici grafiklerinin görünüm sözleşmeleri.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.by_env <- new.env(parent = globalenv())
# Yönetici grafik dili yardımcıları (admin_renderHighchart, admin_grafik_renk,
# oran çubuğu) üretim sırasıyla modülden önce yüklenir.
.by_env$JS <- htmlwidgets::JS
source(file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_analytics.R"),
       encoding = "UTF-8", local = .by_env)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_admin_bilge_yolac.R"),
  encoding = "UTF-8",
  local = .by_env
)
.by_env[["%>%"]] <- magrittr::`%>%`
.by_env$JS <- htmlwidgets::JS

.by_data <- function() {
  list(
    daily_trend = data.frame(
      session_date = c("2026-07-29", "2026-07-28"),
      cnt = c(7, 3), stringsAsFactors = FALSE
    ),
    status_dist = data.frame(
      Status = c("completed", "failed", "stopped", "active", "other"),
      cnt = c(8, 2, 1, 3, 1), stringsAsFactors = FALSE
    ),
    top_users = data.frame(),
    recent_sessions = data.frame()
  )
}

.by_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    .by_env$admin_bilge_yolac_outputs(output, .by_data, list(emptyTable = "Yok"))
  })
}

.by_opts <- function(output_value) {
  jsonlite::fromJSON(as.character(output_value), simplifyVector = FALSE)$x$hc_opts
}

testthat::test_that("Bilge Yolaç günlük eğilimi haftalık eğilim görsel dilini kullanır", {
  testthat::skip_if_not_installed("shiny")
  testthat::skip_if_not_installed("highcharter")
  testthat::skip_if_not_installed("DT")

  shiny::testServer(.by_server, args = list(id = "by"), {
    opts <- .by_opts(output$by_daily_trend_chart)
    seri <- opts$series[[1]]

    testthat::expect_identical(opts$chart$type, "areaspline")
    # Tek seri ana marka tonunu tema değişkeninden alır
    testthat::expect_identical(seri$color, "var(--chart-1)")
    testthat::expect_equal(opts$plotOptions$areaspline$lineWidth, 2.5)
    testthat::expect_equal(opts$plotOptions$areaspline$marker$radius, 3)
    testthat::expect_equal(
      vapply(seri$data, function(p) as.numeric(p$y), numeric(1)),
      c(3, 7)
    )
  })
})

testthat::test_that("Bilge Yolaç durum dağılımı sabit sıralı oran çubuğu ve Diğer parçası üretir", {
  testthat::skip_if_not_installed("shiny")
  testthat::skip_if_not_installed("DT")

  shiny::testServer(.by_server, args = list(id = "by"), {
    html <- as.character(output$by_status_chart$html)

    testthat::expect_true(grepl('class="admin-oran-cubuk"', html, fixed = TRUE))
    testthat::expect_false(grepl("highchart", html, fixed = TRUE))
    # Durumlar sabit sırada kategorik renk alır; tanımsız durum "Diğer"de toplanır.
    testthat::expect_true(grepl(
      'aria-label="Tamamlandı 8 (%53), Başarısız 2 (%13), Durduruldu 1 (%7), Aktif 3 (%20), Diğer 1 (%7)"',
      html, fixed = TRUE
    ))
    testthat::expect_true(grepl("flex-grow: 8; background: var(--chart-1);", html, fixed = TRUE))
    testthat::expect_true(grepl("flex-grow: 2; background: var(--chart-2);", html, fixed = TRUE))
    testthat::expect_true(grepl("flex-grow: 1; background: var(--chart-other);", html, fixed = TRUE))
  })
})
