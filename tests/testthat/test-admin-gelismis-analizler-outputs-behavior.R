# ==============================================================================
# Dosya Yolu: tests/testthat/test-admin-gelismis-analizler-outputs-behavior.R
# Açıklama: R/module_admin_gelismis_analizler.R admin_advanced_analytics_outputs()
#           render fonksiyonlarının davranışsal testleri. Çoklu seri model
#           kullanım trendi (beş renk + Diğer), saatlik ortalama yanıt süresi,
#           söyleşi uzunluğu sütunu ve sıralı model dağılımı çubuğu doğrulanır.
#           Gerçek DB/tarayıcı yoktur; analytics_data reaktifi stub'lanır.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.aa_env <- new.env(parent = globalenv())
# Yönetici grafik dili yardımcıları (admin_renderHighchart, admin_grafik_renk,
# oran çubuğu) üretim sırasıyla modülden önce yüklenir.
.aa_env$JS <- htmlwidgets::JS
source(file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_analytics.R"),
       encoding = "UTF-8", local = .aa_env)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_admin_gelismis_analizler.R"),
  encoding = "UTF-8",
  local = .aa_env
)
.aa_env[["%>%"]] <- magrittr::`%>%`

.aa_full <- function() {
  list(
    model_usage_trend = data.frame(
      ModelUsed = c("m1", "m1", "m2", "m2"),
      usage_date = c("2026-01-01", "2026-01-02", "2026-01-01", "2026-01-02"),
      cnt = c(3, 5, 2, 7), stringsAsFactors = FALSE
    ),
    avg_response_by_hour = data.frame(
      hour_num = c(9, 10, 8), avg_duration = c(2.345, 3.0, 1.5), stringsAsFactors = FALSE
    ),
    chat_length_distribution = data.frame(
      length_bucket = c("3-5 mesaj", "1-2 mesaj"), chat_count = c(12, 30), stringsAsFactors = FALSE
    ),
    model_performance = data.frame(
      ModelUsed = c("m1", "m2"), total_count = c(40, 60), stringsAsFactors = FALSE
    )
  )
}

.aa_empty <- function() {
  bos <- data.frame()
  list(model_usage_trend = bos, avg_response_by_hour = bos,
       chat_length_distribution = bos, model_performance = bos)
}

.aa_server <- function(data_fn, fmt = function(x) as.character(x)) {
  function(id) {
    shiny::moduleServer(id, function(input, output, session) {
      .aa_env$admin_advanced_analytics_outputs(output, data_fn, fmt)
    })
  }
}

.aa_opts <- function(output_value) {
  jsonlite::fromJSON(as.character(output_value), simplifyVector = FALSE)$x$hc_opts
}

test_that("model kullanım trendi her model için ayrı seri üretir ve tarih eksenini formatlar", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.aa_server(.aa_full, fmt = function(x) paste0("T:", x)), args = list(id = "aa"), {
    opts <- .aa_opts(output$model_usage_trend_chart)
    isimler <- vapply(opts$series, function(s) s$name, character(1))
    expect_setequal(isimler, c("m1", "m2"))

    # sapply tarih etiketlerini adlandırılmış üretir; karşılaştırma için ad kaldırılır.
    kategoriler <- unname(unlist(opts$xAxis$categories))
    expect_identical(kategoriler, c("T:2026-01-01", "T:2026-01-02"))

    # m1 serisi tarih sırasına göre 3,5 değerlerini taşır.
    m1 <- Filter(function(s) s$name == "m1", opts$series)[[1]]
    expect_equal(as.numeric(unlist(m1$data)), c(3, 5))
    # En çok kullanılan model ilk kategorik rengi alır (m2: 9 > m1: 8).
    expect_identical(opts$series[[1]]$name, "m2")
    expect_identical(opts$series[[1]]$color, "var(--chart-1)")
  })
})

test_that("model kullanım trendi beşten fazla modeli Diğer serisinde toplar, renk üretmez", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  veri <- function() {
    d <- .aa_full()
    d$model_usage_trend <- data.frame(
      ModelUsed = paste0("m", 1:7), usage_date = "2026-01-01",
      cnt = c(70, 60, 50, 40, 30, 2, 1), stringsAsFactors = FALSE
    )
    d
  }
  shiny::testServer(.aa_server(veri), args = list(id = "aa"), {
    seriler <- .aa_opts(output$model_usage_trend_chart)$series
    expect_identical(vapply(seriler, function(s) s$name, character(1)), c(paste0("m", 1:5), "Diğer"))
    expect_identical(seriler[[6]]$color, "var(--chart-other)")
    nokta <- seriler[[6]]$data[[1]]
    expect_equal(nokta$y, 3)
    expect_match(nokta$kirilim, "m6: 2", fixed = TRUE)
    expect_match(nokta$kirilim, "m7: 1", fixed = TRUE)
    expect_match(seriler[[6]]$tooltip$pointFormat, "{point.kirilim}", fixed = TRUE)
  })
})

test_that("saatlik ortalama yanıt süresi saate göre artan sıralar ve 'Ort. Süre' serisini üretir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.aa_server(.aa_full), args = list(id = "aa"), {
    opts <- .aa_opts(output$avg_response_by_hour_chart)
    expect_true(opts$yAxis$allowDecimals)
    expect_identical(opts$series[[1]]$fillColor, "color-mix(in srgb, var(--chart-1) 12%, transparent)")
    expect_identical(opts$series[[1]]$name, "Ort. Süre")
    expect_identical(opts$series[[1]]$color, "var(--chart-1)")
    # Saat etiketleri 08:00, 09:00, 10:00 sırasıyla.
    expect_identical(unlist(opts$xAxis$categories), c("08:00", "09:00", "10:00"))
  })
})

test_that("söyleşi dağılımı eksik sayıyı sıfır kabul etmez", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")
  veri <- function() {
    d <- .aa_full()
    d$chat_length_distribution$chat_count[1] <- NA_real_
    d
  }
  shiny::testServer(.aa_server(veri), args = list(id = "aa"), {
    expect_error(force(output$chat_length_dist_chart), "Söyleşi dağılımı verileri eksik")
  })
})

test_that("söyleşi uzunluğu sıralı kovaları tek tonlu sütun olarak gösterir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.aa_server(.aa_full), args = list(id = "aa"), {
    opts <- .aa_opts(output$chat_length_dist_chart)
    expect_identical(opts$chart$type, "column")
    # Kovalar sabit sırada; verisi olmayan kova sıfır olarak yerini korur.
    expect_identical(unlist(opts$xAxis$categories),
                     c("1-2 mesaj", "3-5 mesaj", "6-10 mesaj", "11-20 mesaj", "20+ mesaj"))
    seri <- opts$series[[1]]
    expect_identical(seri$color, "var(--chart-1)")
    expect_equal(vapply(seri$data, function(p) as.numeric(p$y), numeric(1)), c(30, 12, 0, 0, 0))
    expect_equal(seri$data[[1]]$oran, 71.4)
  })
})

test_that("model dağılımı çoktan aza sıralı tek tonlu yatay çubuk üretir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.aa_server(.aa_full), args = list(id = "aa"), {
    opts <- .aa_opts(output$model_distribution_chart)
    expect_identical(opts$chart$type, "bar")
    expect_identical(unlist(opts$xAxis$categories), c("m2", "m1"))
    seri <- opts$series[[1]]
    expect_identical(seri$name, "Kullanım")
    expect_identical(seri$color, "var(--chart-1)")
    expect_equal(vapply(seri$data, function(p) p$y, numeric(1)), c(60, 40))
    expect_identical(vapply(seri$data, function(p) p$pay, character(1)), c("%60", "%40"))
    expect_match(opts$tooltip$pointFormat, "{point.pay}", fixed = TRUE)
  })
})

test_that("boş veri tüm gelişmiş analiz grafiklerinde korumayı tetikler ve hata vermez", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.aa_server(.aa_empty), args = list(id = "aa"), {
    expect_error(force(output$model_usage_trend_chart), NA)
    expect_error(force(output$avg_response_by_hour_chart), NA)
    expect_error(force(output$chat_length_dist_chart), NA)
    expect_error(force(output$model_distribution_chart), NA)
  })
})

test_that("adsız model, bilinen modelleri ve Diğer serisinin günlük dökümünü bozmaz", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")
  veri <- function() {
    d <- .aa_full()
    d$model_usage_trend <- data.frame(
      ModelUsed = c("M1", NA_character_, NA_character_), cnt = c(3, 1, 2),
      usage_date = as.Date(c("2026-01-01", "2026-01-01", "2026-01-02"))
    )
    d$model_performance$total_count <- c(0, 0)
    d
  }
  shiny::testServer(.aa_server(veri), args = list(id = "aa"), {
    seriler <- .aa_opts(output$model_usage_trend_chart)$series
    expect_identical(seriler[[1]]$name, "M1")
    expect_equal(as.numeric(unlist(seriler[[1]]$data)), c(3, 0))
    expect_equal(vapply(seriler[[2]]$data, function(p) p$y, numeric(1)), c(1, 2))
    expect_identical(seriler[[2]]$data[[1]]$kirilim, "Model belirtilmemiş: 1")
    dagilim <- .aa_opts(output$model_distribution_chart)
    expect_null(dagilim$subtitle)
    expect_false(grepl("{point.pay}", dagilim$tooltip$pointFormat, fixed = TRUE))
  })
})
