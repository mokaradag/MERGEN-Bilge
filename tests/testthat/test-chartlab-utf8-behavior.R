# Dosya Yolu: tests/testthat/test-chartlab-utf8-behavior.R
# Açıklama: Grafik verisi, özel JSON yazıcısı ve reaktif çizimin kodlama sözleşmesi.

test_that("grafik metinleri türleri, adları ve biçimlendiricileri bozmadan UTF-8 olur", {
  turkce <- intToUtf8(c(231, 287, 305, 246, 351, 252, 199, 286, 304, 214, 350, 220))
  yerel <- enc2native(turkce)
  latin <- iconv("\u00d6mer", "UTF-8", "latin1")
  diller <- intToUtf8(c(0x6771, 0x4eac, 0x1f600))
  tablo <- data.frame(ad = c(latin, yerel), kod = 1:2, grup = factor(c(latin, latin)))
  names(tablo)[1] <- latin
  bicim <- htmlwidgets::JS(paste0("function(){return '", yerel, "';}"))
  girdi <- list(tablo, list(bicim, NULL), I(matrix(c(latin, NA_character_), 1)),
                c("", "ASCII", yerel, turkce, diller), character(), 1.5, TRUE)
  sonuc <- strict_text_tree_utf8(girdi)
  expect_identical(sonuc, girdi)
  expect_identical(base::Encoding(names(sonuc[[1]])[1]), "UTF-8")
  expect_identical(base::Encoding(sonuc[[1]][[1]]), rep("UTF-8", 2))
  expect_identical(base::Encoding(levels(sonuc[[1]]$grup)), "UTF-8")
  expect_identical(base::Encoding(sonuc[[2]][[1]]), "UTF-8")
  expect_identical(charToRaw(sonuc[[4]][3]), charToRaw(turkce))
  expect_identical(charToRaw(sonuc[[4]][5]), charToRaw(diller))
  expect_identical(base::Encoding(latin), "latin1")
})

test_that("grafik sınırı belirsiz ikili veriyi ve bozuk UTF-8'i reddeder", {
  bozuk <- rawToChar(as.raw(c(0xc3, 0x28)))
  Encoding(bozuk) <- "bytes"
  expect_error(strict_text_tree_utf8(list(bozuk)), "ikili")
  Encoding(bozuk) <- "UTF-8"
  expect_error(strict_text_tree_utf8(bozuk), "UTF-8")
  # Gerçek Latin-1 metni UTF-8'e benzeyen baytlar taşısa bile onarılmaz.
  teknik <- rawToChar(as.raw(c(0xc3, 0xb6)))
  Encoding(teknik) <- "latin1"
  expect_identical(strict_text_tree_utf8(teknik), intToUtf8(c(195, 182)))
})

test_that("yerel Türkçe seri hem HTML hem de reaktif grafik çıktısında kayıpsızdır", {
  ad <- "S\u00f6yle\u015fi Say\u0131s\u0131"
  yerel <- enc2native(ad)
  grafik <- function(etiket) {
    highcharter::highchart() |>
      highcharter::hc_title(text = etiket) |>
      highcharter::hc_xAxis(categories = c(etiket, "B", "C")) |>
      highcharter::hc_add_series(name = etiket, data = c(10, 20, 30)) |>
      highcharter::hc_tooltip(formatter = htmlwidgets::JS("function(){return this.y;}"))
  }
  for (etiket in list("ASCII", yerel, ad, iconv("\u00d6mer", "UTF-8", "latin1"))) {
    html <- htmltools::renderTags(htmltools::as.tags(mergen_hc_utf8(grafik(etiket))))$html
    expect_true(grepl(enc2utf8(etiket), html, fixed = TRUE))
  }
  shiny::testServer(function(input, output, session) {
    output$grafik <- mergen_renderHighchart({ return(grafik(input$ad)) })
  }, {
    for (etiket in list(yerel, "ASCII", ad)) {
      session$setInputs(ad = etiket)
      veri <- jsonlite::fromJSON(as.character(output$grafik), simplifyVector = FALSE)
      ayar <- veri$x$hc_opts
      expect_identical(ayar$title$text, enc2utf8(etiket))
      expect_identical(ayar$xAxis$categories[[1]], enc2utf8(etiket))
      expect_identical(ayar$series[[1]]$name, enc2utf8(etiket))
      expect_equal(unlist(ayar$series[[1]]$data), c(10, 20, 30))
      expect_true("hc_opts.tooltip.formatter" %in% unlist(veri$evals))
    }
  })
})

test_that("özel yazıcı UTF-8 yükü ve seçenekleri alır, yalnız geçerli JSON baytları işaretlenir", {
  ad <- "\u00c7\u00f6z\u00fcld\u00fc"
  veri <- list(baslik = iconv(ad, "UTF-8", "latin1"))
  hc <- list(x = list())
  expect_identical(mergen_hc_utf8(hc), hc)
  attr(hc$x, "TOJSON_FUNC") <- function(x, digits) {
    expect_identical(digits, 7L)
    expect_identical(base::Encoding(x$baslik), "UTF-8")
    expect_identical(charToRaw(x$baslik), charToRaw(ad))
    rawToChar(charToRaw(paste0('"', x$baslik, '"')))
  }
  yaz <- attr(mergen_hc_utf8(hc)$x, "TOJSON_FUNC")
  json <- yaz(veri, digits = 7L)
  expect_identical(base::Encoding(json), "UTF-8")
  expect_identical(jsonlite::fromJSON(json), ad)

  attr(hc$x, "TOJSON_FUNC") <- function(x) rawToChar(as.raw(c(34, 195, 40, 34)))
  expect_error(attr(mergen_hc_utf8(hc)$x, "TOJSON_FUNC")(veri), "UTF-8")
})

test_that("bozuk etiket güvenli bir hata kartı üretir ve sonraki çizimi engellemez", {
  shiny::testServer(function(input, output, session) {
    output$grafik <- mergen_renderHighchart({
      hc <- highcharter::highchart()
      ad <- "Geçerli"
      if (isTRUE(input$bozuk)) {
        ad <- rawToChar(as.raw(c(195, 40)))
        Encoding(ad) <- "bytes"
      }
      hc$x$hc_opts$title$text <- ad
      hc <- htmlwidgets::onRender(hc, "function(el, x) {}")
      # Eski sürümde de aynı özel yazıcı yolunu çalıştır.
      if (is.null(attr(hc$x, "TOJSON_FUNC"))) {
        attr(hc$x, "TOJSON_FUNC") <- function(x, ...) jsonlite::toJSON(x, auto_unbox = TRUE, force = TRUE)
      }
      hc
    })
  }, {
    session$setInputs(bozuk = TRUE)
    veri <- jsonlite::fromJSON(as.character(output$grafik), simplifyVector = FALSE)
    expect_identical(veri$x$hc_opts$title$text, "Grafik oluşturulamadı")
    expect_identical(veri$x$hc_opts$subtitle$text, "Grafik metninin kodlaması geçersiz.")
    expect_identical(veri$x$hc_opts$chart$style$fontSize, "16px")
    expect_length(veri$jsHooks, 0L)
    expect_length(veri$evals, 0L)
    session$setInputs(bozuk = FALSE)
    veri <- jsonlite::fromJSON(as.character(output$grafik), simplifyVector = FALSE)
    expect_identical(veri$x$hc_opts$title$text, "Geçerli")
    expect_length(veri$jsHooks$render, 1L)
  })
})

test_that("uzun serinin sonundaki Türkçe ad ve tüm değerler korunur", {
  seri <- rep(list(list(name = "A", y = 5L, color = "#123456")), 5000L)
  seri[[5000L]]$name <- iconv("\u00d6mer", "UTF-8", "latin1")
  sonuc <- strict_text_tree_utf8(seri)
  expect_identical(sonuc, seri)
  expect_identical(base::Encoding(sonuc[[5000L]]$name), "UTF-8")
})

test_that("grafik ölçeği başlıksız çizimi, özel yazı boyutunu ve Türkçe başlığı korur", {
  shiny::testServer(function(input, output, session) {
    output$grafik <- mergen_renderHighchart({
      hc <- highcharter::highchart()
      if (!input$baslik) return(highcharter::hc_title(hc, text = NULL))
      hc |>
        highcharter::hc_chart(style = list(fontFamily = "Inter", fontSize = "19px")) |>
        highcharter::hc_title(text = "Ölçüm")
    })
  }, {
    session$setInputs(baslik = FALSE)
    ilk <- jsonlite::fromJSON(as.character(output$grafik), simplifyVector = FALSE)$x$hc_opts
    expect_identical(ilk$chart$style$fontSize, "16px")
    expect_null(ilk$title$text)
    expect_null(ilk$title$style)
    session$setInputs(baslik = TRUE)
    ikinci <- jsonlite::fromJSON(as.character(output$grafik), simplifyVector = FALSE)$x$hc_opts
    expect_identical(ikinci$chart$style$fontSize, "19px")
    expect_identical(ikinci$chart$style$fontFamily, "Inter")
    expect_identical(ikinci$title$text, "Ölçüm")
    expect_identical(ikinci$title$style$fontSize, "18px")
  })
})
