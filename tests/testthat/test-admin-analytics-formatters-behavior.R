# ==============================================================================
# Dosya Yolu: tests/testthat/test-admin-analytics-formatters-behavior.R
# Açıklama: R/helpers_admin_analytics.R içindeki saf (pure) biçimlendirme
#           yardımcılarının ve Türkçe sabitlerinin DAVRANIŞSAL testleri.
#           Bu helper dosyası daha önce hiçbir test tarafından çağrılmıyordu.
#
#           Gerçek davranış: admin_format_turkish_date() tek bir tarihi
#           "GG Ay" (ör. "05 Mar") biçiminde döndürür ve NA/NULL için ""
#           verir. admin_format_number() tamsayıya yuvarlanmış metin döndürür,
#           NA/NULL için "0" verir. Bu fonksiyonlar üretimde her zaman skaler
#           olarak (vapply ile) çağrılır. Ağ/DB/Shiny sunucusu GEREKMEZ.
# ==============================================================================

# helpers_admin_analytics.R'yi izole bir ortama yükler. Kaynak yüklenirken
# çalışan tek yan etki admin_dt_header_callback <- JS(...) çağrısıdır; bu yüzden
# JS için küçük bir stub sağlanır. UI yardımcıları (div/span/icon) için shiny
# aranır.
.source_admin_analytics_for_test <- function() {
  repo_root <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())

  if (!exists("%||%", envir = globalenv(), inherits = TRUE)) {
    assign("%||%", function(a, b) if (is.null(a)) b else a, envir = globalenv())
  }

  # DT::JS yerine kaynak-zamanı güvenli stub (yalnızca metni döndürür).
  env$JS <- function(...) paste0(...)
  env$showToast <- function(...) invisible(NULL)

  source(
    file.path(repo_root, "R", "helpers_admin_analytics.R"),
    encoding = "UTF-8",
    local = env
  )

  env
}

# ------------------------------------------------------------------------------
# Türkçe sabitler
# ------------------------------------------------------------------------------
testthat::test_that("admin_turkish_months 12 Türkçe ay kısaltması içerir ve ay indeksiyle eşleşir", {
  env <- .source_admin_analytics_for_test()

  testthat::expect_length(env$admin_turkish_months, 12L)
  testthat::expect_identical(env$admin_turkish_months[[1]], "Oca")
  testthat::expect_identical(env$admin_turkish_months[[3]], "Mar")
  testthat::expect_identical(env$admin_turkish_months[[12]], "Ara")
  # Türkçe karakter bütünlüğü korunmalı (Şub / Ağu).
  testthat::expect_identical(env$admin_turkish_months[[2]], "Şub")
  testthat::expect_identical(env$admin_turkish_months[[8]], "Ağu")
})

testthat::test_that("admin_turkish_days Pazartesi'den başlar ve 7 gün içerir", {
  env <- .source_admin_analytics_for_test()

  testthat::expect_length(env$admin_turkish_days, 7L)
  testthat::expect_identical(env$admin_turkish_days[[1]], "Pazartesi")
  testthat::expect_identical(env$admin_turkish_days[[7]], "Pazar")
  # Çarşamba Türkçe karakterlerini korumalı.
  testthat::expect_identical(env$admin_turkish_days[[3]], "Çarşamba")
})

# ------------------------------------------------------------------------------
# admin_format_turkish_date
# ------------------------------------------------------------------------------
testthat::test_that("admin_format_turkish_date tek tarihi 'GG Ay' biçiminde verir", {
  env <- .source_admin_analytics_for_test()

  testthat::expect_identical(env$admin_format_turkish_date(as.Date("2026-03-05")), "05 Mar")
  testthat::expect_identical(env$admin_format_turkish_date(as.Date("2026-01-01")), "01 Oca")
  testthat::expect_identical(env$admin_format_turkish_date(as.Date("2026-12-31")), "31 Ara")
  # Karakter tarih dizesi de kabul edilmeli.
  testthat::expect_identical(env$admin_format_turkish_date("2026-08-09"), "09 Ağu")
})

testthat::test_that("admin_format_turkish_date NA ve NULL için boş dize döndürür", {
  env <- .source_admin_analytics_for_test()

  testthat::expect_identical(env$admin_format_turkish_date(NA), "")
  testthat::expect_identical(env$admin_format_turkish_date(NULL), "")
})

testthat::test_that("admin_format_turkish_date üretimdeki skaler (vapply) çağrı desenini destekler", {
  env <- .source_admin_analytics_for_test()

  tarihler <- as.Date(c("2026-02-10", "2026-05-20", "2026-11-03"))
  etiketler <- vapply(tarihler, env$admin_format_turkish_date, character(1))

  testthat::expect_identical(etiketler, c("10 Şub", "20 May", "03 Kas"))
})

# ------------------------------------------------------------------------------
# admin_format_number
# ------------------------------------------------------------------------------
testthat::test_that("admin_format_number sayıyı tamsayı metnine çevirir", {
  env <- .source_admin_analytics_for_test()

  testthat::expect_identical(env$admin_format_number(1234L), "1234")
  testthat::expect_identical(env$admin_format_number(0L), "0")
  # Ondalık değer tamsayıya indirgenir (as.integer kesme davranışı).
  testthat::expect_identical(env$admin_format_number(7.9), "7")
})

testthat::test_that("admin_format_number NA ve NULL için '0' döndürür", {
  env <- .source_admin_analytics_for_test()

  testthat::expect_identical(env$admin_format_number(NA), "0")
  testthat::expect_identical(env$admin_format_number(NULL), "0")
})

# ------------------------------------------------------------------------------
# Renk paleti ve tooltip teması (saf listeler)
# ------------------------------------------------------------------------------
testthat::test_that("admin_grafik_renk yalnız tema değişkenlerine bağlı sabit sıralı roller taşır", {
  env <- .source_admin_analytics_for_test()

  renk <- env$admin_grafik_renk
  tum <- unlist(renk, use.names = FALSE)
  # Her rol bir CSS değişkenidir; sabit onaltılık renk yoktur.
  testthat::expect_true(all(grepl("^var\\(--[a-z0-9-]+\\)$", tum)))
  # Kategorik sıra sabittir ve beş renkle sınırlıdır (döngüyle çoğaltılmaz).
  testthat::expect_identical(renk$seri, sprintf("var(--chart-%d)", 1:5))
  testthat::expect_identical(renk$ana, renk$seri[[1]])
  # Olumlu/olumsuz ikilisi ayrı tonlardır; ıraksak ölçeğin ortası nötrdür.
  testthat::expect_false(identical(renk$olumlu, renk$olumsuz))
  testthat::expect_identical(renk$irak[[3]], renk$diger)
  testthat::expect_length(renk$rampa, 4L)
})

testthat::test_that("admin_hc_tooltip_theme ipucu rengini tema belirteçlerinden alır", {
  env <- .source_admin_analytics_for_test()

  tema <- env$admin_hc_tooltip_theme()
  testthat::expect_true(is.list(tema))
  testthat::expect_identical(tema$backgroundColor, "var(--chart-tooltip-bg)")
  testthat::expect_identical(tema$borderColor, "var(--color-border-strong)")
  testthat::expect_identical(tema$style$color, "var(--color-text)")
  testthat::expect_false(isTRUE(tema$shadow))
})

testthat::test_that("admin_hc_sade grafiğe saydam zemin, sabit seri sırası ve sessiz eksen verir", {
  testthat::skip_if_not_installed("highcharter")
  env <- .source_admin_analytics_for_test()

  hc <- highcharter::highchart() |>
    highcharter::hc_xAxis(categories = c("a", "b"), labels = list(style = list(color = "red"))) |>
    highcharter::hc_add_series(data = c(1, 2))
  o <- env$admin_hc_sade(hc)$x$hc_opts

  testthat::expect_identical(o$chart$backgroundColor, "transparent")
  testthat::expect_identical(o$colors, env$admin_grafik_renk$seri)
  # Grafiğin kendi verdiği değer korunur, boş kalanlar sessiz tonla dolar.
  testthat::expect_identical(o$xAxis$labels$style$color, "red")
  testthat::expect_identical(o$xAxis$gridLineColor, "var(--chart-grid)")
  testthat::expect_identical(o$tooltip$backgroundColor, "var(--chart-tooltip-bg)")
  testthat::expect_identical(o$plotOptions$series$dataLabels$style$textOutline, "none")
  # Highchart olmayan değer olduğu gibi döner.
  testthat::expect_identical(env$admin_hc_sade("x"), "x")
})

testthat::test_that("admin_hc_sade sayım ekseninde kesirli çentik üretmez, çubukları inceltir", {
  testthat::skip_if_not_installed("highcharter")
  env <- .source_admin_analytics_for_test()

  hc <- highcharter::highchart() |>
    highcharter::hc_yAxis(title = list(text = "Sayı")) |>
    highcharter::hc_add_series(type = "bar", data = c(3))
  o <- env$admin_hc_sade(hc)$x$hc_opts
  testthat::expect_false(o$yAxis$allowDecimals)
  testthat::expect_identical(o$plotOptions$series$maxPointWidth, 36)
  # Veri varken boş not eklenmez.
  testthat::expect_null(o$subtitle)

  # Grafiğin kendi verdiği değer korunur.
  hc2 <- highcharter::highchart() |>
    highcharter::hc_yAxis(allowDecimals = TRUE) |>
    highcharter::hc_plotOptions(series = list(maxPointWidth = 12)) |>
    highcharter::hc_add_series(data = c(0.5))
  o2 <- env$admin_hc_sade(hc2)$x$hc_opts
  testthat::expect_true(o2$yAxis$allowDecimals)
  testthat::expect_identical(o2$plotOptions$series$maxPointWidth, 12)
})

testthat::test_that("admin_hc_sade tek noktalı seride işareti açar, çok noktalıya dokunmaz", {
  testthat::skip_if_not_installed("highcharter")
  env <- .source_admin_analytics_for_test()

  hc <- highcharter::highchart() |>
    highcharter::hc_plotOptions(areaspline = list(marker = list(enabled = FALSE))) |>
    highcharter::hc_add_series(type = "areaspline", data = c(4)) |>
    highcharter::hc_add_series(type = "areaspline", data = c(1, 2, 3))
  o <- env$admin_hc_sade(hc)$x$hc_opts
  testthat::expect_true(o$series[[1]]$marker$enabled)
  testthat::expect_null(o$series[[2]]$marker)
})

testthat::test_that("admin_hc_sade verisiz grafikte boş kart yerine ortada sessiz not gösterir", {
  testthat::skip_if_not_installed("highcharter")
  env <- .source_admin_analytics_for_test()

  o <- env$admin_hc_sade(highcharter::highchart())$x$hc_opts
  testthat::expect_identical(o$subtitle$text, "Henüz veri yok")
  testthat::expect_identical(o$lang$noData, "")
  testthat::expect_identical(o$subtitle$verticalAlign, "middle")
  testthat::expect_identical(o$subtitle$style$color, "var(--chart-axis)")
})

testthat::test_that("admin_bos_tablo başlıksız tek satırlı sessiz not tablosu üretir", {
  testthat::skip_if_not_installed("DT")
  env <- .source_admin_analytics_for_test()

  dt <- env$admin_bos_tablo()
  testthat::expect_true(inherits(dt, "datatables"))
  testthat::expect_true(grepl("admin-bos-tablo", dt$x$container, fixed = TRUE))
  testthat::expect_identical(dt$x$data$Bilgi, "Henüz veri yok")
})

testthat::test_that("admin_oran_cubugu parçaları oranlı, açıklamayı yüzdeli ve erişilebilir üretir", {
  testthat::skip_if_not_installed("shiny")
  env <- .source_admin_analytics_for_test()

  html <- as.character(env$admin_oran_cubugu(
    adlar = c("Beğeni", "Beğenmeme"), sayilar = c(3, 1),
    renkler = c("var(--chart-3)", "var(--chart-2)"), vurgu = 1L
  ))
  testthat::expect_true(grepl('class="admin-oran-deger">%75<', html, fixed = TRUE))
  testthat::expect_true(grepl('role="img" aria-label="Beğeni 3 (%75), Beğenmeme 1 (%25)"', html, fixed = TRUE))
  testthat::expect_true(grepl("flex-grow: 3; background: var(--chart-3);", html, fixed = TRUE))
  testthat::expect_true(grepl('class="admin-oran-yuzde">%25<', html, fixed = TRUE))

  # Toplam sıfırsa boş durum metni gösterilir.
  bos <- as.character(env$admin_oran_cubugu(c("A", "B"), c(0, 0), c("var(--chart-1)", "var(--chart-2)")))
  testthat::expect_true(grepl("Henüz veri yok", bos, fixed = TRUE))
  # Satır içi stile tema değişkeni dışında renk giremez.
  testthat::expect_error(env$admin_oran_cubugu("A", 1, "red;position:fixed"))
})

testthat::test_that("admin_oran_cubugu_kod kodları sabit sıraya dizer, tanımsızları Diğer'de toplar", {
  testthat::skip_if_not_installed("shiny")
  env <- .source_admin_analytics_for_test()

  html <- as.character(env$admin_oran_cubugu_kod(
    kodlar = c("dislike", "like", "x"), sayilar = c(2, 5, 1),
    sira = c("like", "dislike"), etiketler = c("Beğeni", "Beğenmeme"),
    renkler = c("var(--chart-3)", "var(--chart-2)")
  ))
  testthat::expect_true(grepl('aria-label="Beğeni 5 (%62), Beğenmeme 2 (%25), Diğer 1 (%12)"', html, fixed = TRUE))
  testthat::expect_true(grepl("background: var(--chart-other);", html, fixed = TRUE))
  # Boş veri çerçevesi hata vermez.
  bos <- as.character(env$admin_oran_cubugu_kod(NULL, NULL, "like", "Beğeni", "var(--chart-3)"))
  testthat::expect_true(grepl("Henüz veri yok", bos, fixed = TRUE))
})

testthat::test_that("admin_hc_rampa_hucreleri değeri dört basamağa yerleştirir, sıfırı boş yüzey yapar", {
  env <- .source_admin_analytics_for_test()

  hucre <- env$admin_hc_rampa_hucreleri(list(list(0, 0, 0), list(1, 0, 1), list(2, 0, 8)))
  testthat::expect_identical(hucre[[1]]$color, "var(--color-surface-2)")
  testthat::expect_identical(hucre[[2]]$color, "var(--chart-ramp-1)")
  testthat::expect_identical(hucre[[3]]$color, "var(--chart-ramp-4)")
  # Koyu basamakta okunur kalmak için yazı mürekkebi değişir.
  testthat::expect_identical(hucre[[2]]$dataLabels$style$color, "var(--chart-ramp-ink-low)")
  testthat::expect_identical(hucre[[3]]$dataLabels$style$color, "var(--chart-ramp-ink-high)")
  testthat::expect_identical(hucre[[3]]$value, 8)
})

testthat::test_that("admin_nokta_etiket metni kaçırır ve yalnız tema rengi kabul eder", {
  env <- .source_admin_analytics_for_test()

  html <- env$admin_nokta_etiket(c("<i>x</i>", "Beğeni"), c("var(--chart-2)", "var(--chart-3)"))
  testthat::expect_identical(
    html[[2]], '<span class="admin-nokta-etiket" style="--nokta: var(--chart-3);">Beğeni</span>'
  )
  testthat::expect_true(grepl("&lt;i&gt;x&lt;/i&gt;", html[[1]], fixed = TRUE))
  testthat::expect_error(env$admin_nokta_etiket("x", "#ff0000"))
})

testthat::test_that("admin_turkish_dt_language Türkçe DataTable etiketlerini içerir", {
  env <- .source_admin_analytics_for_test()

  dil <- env$admin_turkish_dt_language
  testthat::expect_true(is.list(dil))
  testthat::expect_identical(dil$search, "Ara:")
  testthat::expect_identical(dil$zeroRecords, "Eşleşen kayıt bulunamadı")
  testthat::expect_identical(dil$paginate$first, "İlk")
  testthat::expect_true(is.list(dil$aria))
})

# ------------------------------------------------------------------------------
# HTML üreten yardımcılar (shiny etiket fonksiyonları gerekir)
# ------------------------------------------------------------------------------
testthat::test_that("admin_create_metric_card etiketi, değeri ve ipucunu simgesiz sade hücre olarak işler", {
  testthat::skip_if_not_installed("shiny")
  suppressMessages(library(shiny))

  env <- .source_admin_analytics_for_test()

  kart <- env$admin_create_metric_card(
    title = "Toplam Hata",
    value = "42",
    tooltip = "Toplam hata sayısı"
  )
  html <- as.character(kart)

  testthat::expect_identical(kart$attribs$class, "metric-card")
  # Okuma sırası: etiket, ardından değer.
  testthat::expect_match(html, '<span class="metric-title">Toplam Hata</span>\\s*<span class="metric-value">42</span>')
  # Sade pano: simge karesi ve ton sınıfı üretilmez.
  testthat::expect_false(grepl("metric-icon", html, fixed = TRUE))
  testthat::expect_false(grepl("<i ", html, fixed = TRUE))
  testthat::expect_identical(kart$attribs$tabindex, "0")
  testthat::expect_null(env$admin_create_metric_card("Sayı", "8")$attribs$tabindex)
  testthat::expect_true(grepl("data-admin-tooltip", html, fixed = TRUE))
  testthat::expect_true(grepl("Toplam hata sayısı", html, fixed = TRUE))
})

testthat::test_that("admin_create_info_button ipucu metnini ve tooltip tetiğini taşır", {
  testthat::skip_if_not_installed("shiny")
  suppressMessages(library(shiny))

  env <- .source_admin_analytics_for_test()

  btn <- env$admin_create_info_button("Bu metrik neyi gösterir")
  html <- as.character(btn)

  testthat::expect_true(grepl("info-btn", html, fixed = TRUE))
  testthat::expect_identical(btn$attribs$tabindex, "0")
  testthat::expect_identical(btn$attribs$role, "img")
  testthat::expect_identical(btn$attribs[["aria-label"]], btn$attribs[["data-admin-tooltip"]])
  testthat::expect_true(grepl("data-admin-tooltip", html, fixed = TRUE))
  testthat::expect_true(grepl("Bu metrik neyi", html, fixed = TRUE))
})

testthat::test_that("oran başlığı, açıklama ve erişilebilir ad uç değerleri ayırır", {
  env <- .source_admin_analytics_for_test()
  cubuk <- function(x) as.character(env$admin_oran_cubugu(
    c("Beğeni", "Beğenmeme"), x, env$admin_grafik_renk$seri[1:2], 1L
  ))
  kucuk <- cubuk(c(249, 1))
  testthat::expect_match(kucuk, 'class="admin-oran-deger">%99,6<', fixed = TRUE)
  testthat::expect_match(kucuk, 'class="admin-oran-yuzde">%0,4<', fixed = TRUE)
  testthat::expect_match(kucuk, 'aria-label="Beğeni 249 (%99,6), Beğenmeme 1 (%0,4)"', fixed = TRUE)
  tam <- cubuk(c(250, 0))
  testthat::expect_match(tam, 'class="admin-oran-deger">%100<', fixed = TRUE)
  testthat::expect_match(tam, 'class="admin-oran-yuzde">%0<', fixed = TRUE)
  testthat::expect_match(tam, 'aria-label="Beğeni 250 (%100), Beğenmeme 0 (%0)"', fixed = TRUE)
  testthat::expect_match(cubuk(c(1, 999)), 'class="admin-oran-deger">%0,1<', fixed = TRUE)
  testthat::expect_match(cubuk(c(1, 100000)), "100.000 (&gt;%99,9)", fixed = TRUE)
  testthat::expect_match(cubuk(c(1, 100000)), 'class="admin-oran-yuzde">&lt;%0,1<', fixed = TRUE)
  testthat::expect_match(cubuk(c(10, NA_real_)), "Veri eksik", fixed = TRUE)
})

testthat::test_that("boş nokta listesi ve gerçek sıfır ayrı işlenir, yığın etiketi temayı izler", {
  env <- .source_admin_analytics_for_test()
  grafik <- function(veri) {
    opts <- list(series = list(list(data = veri)), yAxis = list(stackLabels = list(enabled = TRUE)))
    hc <- structure(list(x = list(hc_opts = opts)), class = "highchart")
    env$admin_hc_sade(hc)$x$hc_opts
  }
  testthat::expect_identical(grafik(list())$subtitle$text, "Henüz veri yok")
  testthat::expect_null(grafik(list(0))$subtitle)
  testthat::expect_identical(grafik(list(0))$yAxis$stackLabels$style$color, "var(--color-text)")
})

testthat::test_that("öncelik eğrileri tema rampasının saydamlığını korur", {
  env <- .source_admin_analytics_for_test()
  for (renk in c(env$admin_grafik_renk$rampa, env$admin_grafik_renk$diger)) {
    seri <- list(data = list(1, 2), color = renk, fillOpacity = 0.75)
    hc <- structure(list(x = list(hc_opts = list(series = list(seri)))), class = "highchart")
    sonuc <- env$admin_hc_sade(hc)$x$hc_opts$series[[1]]
    testthat::expect_null(sonuc$fillOpacity)
    testthat::expect_identical(sonuc$fillColor, paste0("color-mix(in srgb, ", renk, " 75%, transparent)"))
  }
})
