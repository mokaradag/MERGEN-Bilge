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
  sonuc <- .mergen_hc_payload_utf8(girdi)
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
  expect_error(.mergen_hc_payload_utf8(list(bozuk)), "ikili")
  Encoding(bozuk) <- "UTF-8"
  expect_error(.mergen_hc_payload_utf8(bozuk), "UTF-8")
  # Gerçek Latin-1 metni UTF-8'e benzeyen baytlar taşısa bile onarılmaz.
  teknik <- rawToChar(as.raw(c(0xc3, 0xb6)))
  Encoding(teknik) <- "latin1"
  expect_identical(.mergen_hc_payload_utf8(teknik), intToUtf8(c(195, 182)))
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
