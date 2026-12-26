# ==============================================================================
# Dosya Yolu: tests/testthat/test-admin-geri-bildirim-outputs-behavior.R
# Açıklama: R/module_admin_geri_bildirim_outputs.R içindeki admin_gb_outputs()
#           highcharter/DT render fonksiyonlarının davranışsal "golden"
#           testleri. Tek eksenli günlük trend, memnuniyet ve NPS oran çubukları,
#           NPS gösterge hesabı ve etiket sıklığı çubuğunun seri adı, verisi, renk eşlemesi
#           ve boş-veri koruması doğrulanır. Renderer'lar modülden BİREBİR
#           çıkarıldığı için bu sözleşme grafik davranışının korunduğunu kanıtlar.
#           Gerçek DB/tarayıcı yoktur; veri reaktifleri stub'lanır.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.gbo_env <- new.env(parent = globalenv())
# Yönetici grafik dili yardımcıları (admin_renderHighchart, admin_grafik_renk,
# oran çubuğu) üretim sırasıyla modülden önce yüklenir.
.gbo_env$JS <- htmlwidgets::JS
source(file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_analytics.R"),
       encoding = "UTF-8", local = .gbo_env)
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_chartlab.R"),
  encoding = "UTF-8",
  local = .gbo_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "helpers_admin_geri_bildirim_output_tables.R"),
  encoding = "UTF-8",
  local = .gbo_env
)
source(
  file.path(resolve_repo_root_for_tests(), "R", "module_admin_geri_bildirim_outputs.R"),
  encoding = "UTF-8",
  local = .gbo_env
)
# Renderer'ların çağrı anında çözdüğü global yardımcıları enjekte et.
.gbo_env[["%>%"]] <- magrittr::`%>%`
.gbo_env$JS <- htmlwidgets::JS
.gbo_env$admin_dt_header_callback <- htmlwidgets::JS("function(thead) {}")
.gbo_env$admin_turkish_dt_language <- list(emptyTable = "Veri yok")
.gbo_env$admin_format_turkish_date <- function(d) format(as.Date(d), "%d.%m")

# Dolu veri: testte kullanılan tüm reaktif alanları içerir.
.gbo_full <- function() {
  list(
    gunluk_trend = data.frame(
      tarih = c("2026-01-01", "2026-01-02", "2026-01-03"),
      cnt = c(4, 7, 5),
      ort_memnuniyet = c(3.5, 4.2, 4.0),
      stringsAsFactors = FALSE
    ),
    memnuniyet_dagilim = data.frame(
      Memnuniyet = c(1, 3, 5),
      cnt = c(2, 6, 12),
      stringsAsFactors = FALSE
    ),
    nps_dagilim = data.frame(
      toplam = 20, promoter = 12, passive = 5, detractor = 3,
      stringsAsFactors = FALSE
    ),
    kullanici_memnuniyet = data.frame(
      KullaniciAdi = c("Ayşe"), bildirim_sayisi = c(3),
      ort_memnuniyet = c(4.33), ort_nps = c(8.5),
      son_bildirim = c("2026-01-03 10:00:00"),
      stringsAsFactors = FALSE
    )
  )
}

.gbo_etiket <- function() {
  data.frame(
    etiket = c("tasarim", "performans"),
    cnt = c(9, 4),
    etiket_tr = c("Tasarım Önerisi", "Performans"),
    stringsAsFactors = FALSE
  )
}

.gbo_empty <- function() {
  bos <- data.frame()
  list(gunluk_trend = bos, memnuniyet_dagilim = bos, nps_dagilim = bos,
       kullanici_memnuniyet = bos)
}
.gbo_etiket_empty <- function() data.frame()

# admin_gb_outputs'u bir moduleServer içinde saran yardımcı.
.gbo_server <- function(data_fn, etiket_fn) {
  function(id) {
    shiny::moduleServer(id, function(input, output, session) {
      .gbo_env$admin_gb_outputs(output, data_fn, etiket_fn)
    })
  }
}

.gbo_opts <- function(output_value) {
  jsonlite::fromJSON(as.character(output_value), simplifyVector = FALSE)$x$hc_opts
}
.gbo_series <- function(output_value) .gbo_opts(output_value)$series

test_that("günlük trend tek eksenli tek tonlu sütun, ortalama memnuniyet ipucunda", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.gbo_server(.gbo_full, .gbo_etiket), args = list(id = "gb"), {
    opts <- .gbo_opts(output$gb_gunluk_trend_chart)
    seri <- opts$series
    # Çift eksen kalktı: tek y ekseni ve tek seri.
    expect_identical(opts$yAxis$title$text, "Bildirim Sayısı")
    expect_length(seri, 1L)
    expect_identical(seri[[1]]$name, "Bildirim Sayısı")
    expect_identical(seri[[1]]$type, "column")
    expect_identical(seri[[1]]$color, "var(--chart-1)")
    expect_equal(vapply(seri[[1]]$data, function(p) as.numeric(p$y), numeric(1)), c(4, 7, 5))
    expect_equal(vapply(seri[[1]]$data, function(p) as.numeric(p$memnuniyet), numeric(1)), c(3.5, 4.2, 4.0))
    expect_true(grepl("{point.memnuniyet}", opts$tooltip$pointFormat, fixed = TRUE))
  })
})

test_that("memnuniyet oran çubuğu 5 seviyeyi ıraksak tonlarla ve sayılarla gösterir", {
  skip_if_not_installed("shiny")

  shiny::testServer(.gbo_server(.gbo_full, .gbo_etiket), args = list(id = "gb"), {
    html <- as.character(output$gb_memnuniyet_polar_chart$html)
    # Memnuniyet 1->2, 3->6, 5->12; 2 ve 4 boş (0) ama açıklamada yer alır.
    expect_true(grepl(
      'aria-label="Çok Kötü 2 (%10), Kötü 0 (%0), Orta 6 (%30), İyi 0 (%0), Çok İyi 12 (%60)"',
      html, fixed = TRUE
    ))
    expect_true(grepl("flex-grow: 2; background: var(--chart-2);", html, fixed = TRUE))
    expect_true(grepl("flex-grow: 6; background: var(--chart-other);", html, fixed = TRUE))
    expect_true(grepl("flex-grow: 12; background: var(--chart-3);", html, fixed = TRUE))
    # Boş parça çubukta yer kaplamaz.
    expect_false(grepl("flex-grow: 0;", html, fixed = TRUE))
  })
})

test_that("NPS göstergesi değeri (promoter-detractor)/toplam*100, rengi tek marka tonu", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.gbo_server(.gbo_full, .gbo_etiket), args = list(id = "gb"), {
    seri <- .gbo_series(output$gb_nps_gauge_chart)
    # (12 - 3) / 20 * 100 = 45
    nps_pt <- seri[[1]]$data[[1]]
    expect_equal(as.numeric(nps_pt$y), 45)
    expect_identical(nps_pt$color, "var(--chart-1)")
    # Göstergede ızgara/çentik çizgisi çizilmez; iz ızgara tonundadır.
    opts <- jsonlite::fromJSON(as.character(output$gb_nps_gauge_chart), simplifyVector = FALSE)$x$hc_opts
    expect_equal(opts$yAxis$gridLineWidth, 0)
    expect_equal(opts$yAxis$minorTickWidth, 0)
    expect_identical(opts$pane$background$backgroundColor, "var(--chart-grid)")
  })
})

test_that("haftalık NPS trendi segmentleri üst üste sütunla, sabit segment renkleriyle gösterir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  veri <- function() {
    d <- .gbo_full()
    d$nps_trend <- data.frame(
      yil = c(2026, 2026), hafta = c(1, 2),
      hafta_basi = c("2026-01-05", "2026-01-12"),
      promoter = c(3, 4), passive = c(1, 2), detractor = c(2, 0),
      stringsAsFactors = FALSE
    )
    d
  }
  shiny::testServer(.gbo_server(veri, .gbo_etiket), args = list(id = "gb"), {
    opts <- jsonlite::fromJSON(as.character(output$gb_nps_trend_chart), simplifyVector = FALSE)$x$hc_opts
    expect_identical(opts$chart$type, "column")
    expect_identical(opts$plotOptions$column$stacking, "normal")
    renkler <- vapply(opts$series, function(s) s$color, character(1))
    expect_identical(renkler, c("var(--chart-3)", "var(--chart-other)", "var(--chart-2)"))
    # Yumuşatılmış alan dolgusu kalmaz.
    expect_true(all(vapply(opts$series, function(s) is.null(s$fillOpacity), logical(1))))
  })
})

test_that("yanıtsız NPS toplamı ile eksik dağılım ayrılır", {
  skip_if_not_installed("shiny")
  for (adet in c(0L, 1L)) {
    veri <- function() {
      d <- .gbo_full()
      d$nps_dagilim <- data.frame(toplam = adet, promoter = NA_real_, passive = NA_real_, detractor = NA_real_)
      d
    }
    shiny::testServer(.gbo_server(veri, .gbo_etiket), args = list(id = "gb"), {
      beklenen <- if (adet == 0L) "Henüz veri yok" else "Veri eksik"
      expect_match(as.character(output$gb_nps_pie_chart$html), beklenen, fixed = TRUE)
    })
  }
})

test_that("NPS segment oran çubuğu destekçi oranını vurgular", {
  skip_if_not_installed("shiny")

  shiny::testServer(.gbo_server(.gbo_full, .gbo_etiket), args = list(id = "gb"), {
    html <- as.character(output$gb_nps_pie_chart$html)
    expect_true(grepl('class="admin-oran-deger">%60<', html, fixed = TRUE))
    expect_true(grepl('aria-label="Destekçi (9-10) 12 (%60), Pasif (7-8) 5 (%25), Eleştirmen (0-6) 3 (%15)"',
                      html, fixed = TRUE))
  })
})

test_that("etiket sıklığı çoktan aza sıralı tek tonlu çubuk üretir", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.gbo_server(.gbo_full, .gbo_etiket), args = list(id = "gb"), {
    opts <- .gbo_opts(output$gb_etiket_bar_chart)
    expect_identical(unlist(opts$xAxis$categories), c("Tasarım Önerisi", "Performans"))
    expect_identical(opts$series[[1]]$color, "var(--chart-1)")
    expect_equal(as.numeric(unlist(opts$series[[1]]$data)), c(9, 4))
  })
})

test_that("boş veri grafikleri hatasız boş highchart, oran çubukları boş durum metni döndürür", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("highcharter")

  shiny::testServer(.gbo_server(.gbo_empty, .gbo_etiket_empty), args = list(id = "gb"), {
    for (out in list(output$gb_gunluk_trend_chart, output$gb_nps_gauge_chart, output$gb_etiket_bar_chart)) {
      expect_error(force(out), NA)
      j <- jsonlite::fromJSON(as.character(out), simplifyVector = FALSE)
      expect_true(is.null(j$x$hc_opts$series) || length(j$x$hc_opts$series) == 0)
    }
    for (out in list(output$gb_memnuniyet_polar_chart, output$gb_nps_pie_chart)) {
      expect_true(grepl("Henüz veri yok", as.character(out$html), fixed = TRUE))
    }
  })
})

test_that("kullanıcı memnuniyet tablosu dolu ve boş veride hatasız render olur", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("DT")

  shiny::testServer(.gbo_server(.gbo_full, .gbo_etiket), args = list(id = "gb"), {
    expect_error(force(output$gb_kullanici_tablo), NA)
  })
  shiny::testServer(.gbo_server(.gbo_empty, .gbo_etiket_empty), args = list(id = "gb"), {
    expect_error(force(output$gb_kullanici_tablo), NA)
  })
})

test_that("toplamı okunamayan NPS dağılımında yanıltıcı oran çizilmez", {
  for (adet in list(NULL, NA_real_, 0L)) {
    veri <- .gbo_full()
    veri$nps_dagilim$toplam <- adet
    shiny::testServer(.gbo_server(function() veri, .gbo_etiket), args = list(id = "gb"), {
      html <- as.character(output$gb_nps_pie_chart$html)
      expect_match(html, "admin-oran-bos", fixed = TRUE)
      expect_match(html, if (identical(adet, 0L)) "Henüz veri yok" else "Veri eksik", fixed = TRUE)
    })
  }
})
