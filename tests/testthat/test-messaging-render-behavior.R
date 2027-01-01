# ==============================================================================
# Dosya Yolu: tests/testthat/test-messaging-render-behavior.R
# Açıklama: R/helpers_messaging.R mesaj/HTML işleme yardımcılarının davranışsal
#           testleri. parse_ai_response_robustly (kod çiti var/yok) ve
#           process_message_content (kullanıcı/ai, boş içerik) doğrulanır.
#           Ham HTML güvenlik sınırı (script kaçışı) da kontrol edilir.
#           Gerçek LLM/DB gerektirmez; commonmark/stringr ile çevrimdışı çalışır.
# ==============================================================================

testthat::local_edition(3)

if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))  # create_code_block_html HTML() kullanır
}

.msg_env <- new.env(parent = globalenv())
# Bağımlılık sırası: markdown güvenliği -> dil/kod yardımcıları -> mesaj işleme.
for (f in c("helpers_markdown_safety.R", "helpers_language.R", "helpers_pk_answer_compose.R", "helpers_messaging.R")) {
  source(file.path(resolve_repo_root_for_tests(), "R", f), encoding = "UTF-8", local = .msg_env)
}

.sessiz <- function(expr) {
  invisible(utils::capture.output(res <- expr))
  res
}

# -----------------------------------------------------------------------------
# parse_ai_response_robustly
# -----------------------------------------------------------------------------

test_that("parse_ai_response_robustly kod çiti yokken markdown'ı HTML'e çevirir (has_code FALSE)", {
  skip_if_not_installed("commonmark")

  sonuc <- .msg_env$parse_ai_response_robustly("Merhaba **dünya**")
  expect_false(isTRUE(sonuc$has_code))
  expect_true(grepl("<strong>dünya</strong>", sonuc$html, fixed = TRUE))
})

test_that("parse_ai_response_robustly tek kod çiti olduğunda kod bloğu üretir (has_code TRUE)", {
  skip_if_not_installed("commonmark")
  skip_if_not_installed("shiny")

  sonuc <- .msg_env$parse_ai_response_robustly("Önce metin\n```r\nx <- 1\n```\nSonra metin")
  expect_true(isTRUE(sonuc$has_code))
  expect_true(nchar(sonuc$html) > 0)
  # Kod içeriği (değişken adı) çıktıda yer almalı.
  expect_true(grepl("x", sonuc$html, fixed = TRUE))
})

test_that("parse_ai_response_robustly etiketsiz kod bloğunda açılış çitini bırakmaz", {
  skip_if_not_installed("commonmark")
  skip_if_not_installed("shiny")

  # Dil etiketi olmayan blokta `language` "auto" olur; bu bir DİL ADI DEĞİLDİR.
  # "```auto" deseni eşleşmediği için açılış çiti kod içeriğinde kalıyor ve kod
  # bloğunun ilk satırında ``` görünüyordu (kopyalanan kod bozuk oluyordu).
  sonuc <- .msg_env$parse_ai_response_robustly("Önce metin\n```\nprint(1)\nx <- 2\n```\nSonra")

  expect_true(isTRUE(sonuc$has_code))
  expect_true(grepl("print(1)", sonuc$html, fixed = TRUE))
  # Kod gövdesinde artık çit satırı kalmamalı. Ters tırnak HTML kaçışına
  # girmediği için kaçırılmış biçim de ayrıca denetlenir.
  expect_false(grepl("&#96;", sonuc$html, fixed = TRUE))
  expect_false(grepl("```", sonuc$html, fixed = TRUE))
})

test_that("parse_ai_response_robustly etiketli kod bloğunun dilini korur", {
  skip_if_not_installed("commonmark")
  skip_if_not_installed("shiny")

  sonuc <- .msg_env$parse_ai_response_robustly("```python\nx = 1\n```")
  expect_true(isTRUE(sonuc$has_code))
  expect_true(grepl("x = 1", sonuc$html, fixed = TRUE))
  expect_false(grepl("```", sonuc$html, fixed = TRUE))
  # Test adı DİL korumasını iddia eder; dil işareti gerçekten doğrulanmalıdır.
  # Aksi hâlde parse_ai_response_robustly etiketi tamamen düşürse bile geçerdi.
  expect_true(grepl("data-lang=\"python\"", sonuc$html, fixed = TRUE))
})

test_that("parse_ai_response_robustly literal \\n dizilerini gerçek satır sonuna çevirir", {
  skip_if_not_installed("commonmark")

  # Girdi 'satir1\nsatir2' (literal ters bölü + n) -> markdown öncesi gerçek satıra döner.
  sonuc <- .msg_env$parse_ai_response_robustly("satir1\\nsatir2")
  expect_false(isTRUE(sonuc$has_code))
  expect_true(grepl("satir1", sonuc$html, fixed = TRUE))
  expect_true(grepl("satir2", sonuc$html, fixed = TRUE))
})

test_that("parse_ai_response_robustly ham script etiketini aktif HTML olarak bırakmaz (güvenlik)", {
  skip_if_not_installed("commonmark")

  sonuc <- .msg_env$parse_ai_response_robustly("Zararlı: <script>alert(1)</script>")
  expect_false(grepl("<script>alert(1)</script>", sonuc$html, fixed = TRUE))
})

# -----------------------------------------------------------------------------
# process_message_content
# -----------------------------------------------------------------------------

test_that("process_message_content kullanıcı düz metnini markdown HTML olarak işler", {
  skip_if_not_installed("commonmark")

  sonuc <- .sessiz(.msg_env$process_message_content("merhaba **kalın**", "user"))
  expect_false(isTRUE(sonuc$has_code))
  expect_true(grepl("merhaba", sonuc$html, fixed = TRUE))
  expect_true(grepl("<strong>kalın</strong>", sonuc$html, fixed = TRUE))
})

test_that("process_message_content ai mesajında markdown vurgusunu render eder", {
  skip_if_not_installed("commonmark")

  sonuc <- .sessiz(.msg_env$process_message_content("Sonuç: **önemli**", "ai"))
  expect_false(isTRUE(sonuc$has_code))
  expect_true(grepl("<strong>önemli</strong>", sonuc$html, fixed = TRUE))
})

test_that("process_message_content uzunluğu sıfır içeriği güvenle boş stringe indirger", {
  skip_if_not_installed("commonmark")

  sonuc <- .sessiz(.msg_env$process_message_content(character(0), "ai"))
  expect_false(isTRUE(sonuc$has_code))
  expect_true(is.character(sonuc$html))
})

test_that("uzun yanıtta kaynak ve takip sorusu eylem düğmelerinden önce gezilir", {
  mesaj <- list(id = "ornek", type = "assistant", timestamp = "12:00", content = "Kaynak",
                html_content = paste0('<a href="#bilgi">Kaynak</a>', strrep("<p>Yanıt</p>", 55)),
                followups = "Devam?")
  balon <- .msg_env$render_message_bubble_ui(mesaj, list(user_config = list()))
  belge <- xml2::read_html(as.character(balon))
  odaklar <- xml2::xml_find_all(belge, "//a | //button")
  expect_identical(xml2::xml_attr(odaklar[1], "href"), "#bilgi")
  expect_identical(xml2::xml_attr(odaklar[2], "class"), "followup-option")
  expect_identical(xml2::xml_attr(odaklar[3], "id"), "like_ornek")
})

test_that("eski satır ayraçları düzyazıyı açar ve kod kaçışlarını korur", {
  girdi <- 'Önce\\n`x\\ny`\\n```python\\nprint("\\n")\\n```\\nSonra'
  beklenen <- 'Önce\n`x\\ny`\n```python\nprint("\\n")\n```\nSonra'
  expect_identical(.msg_env$mb_mesaj_satirlari(girdi), beklenen)
  expect_identical(.msg_env$mb_mesaj_satirlari(beklenen), beklenen)
  for (isle in list(.msg_env$process_message_content, .msg_env$parse_ai_response_robustly)) {
    sonuc <- isle(girdi)
    expect_true(sonuc$has_code)
    expect_match(sonuc$html, 'data-lang="python"', fixed = TRUE)
    expect_match(sonuc$html, '\\n', fixed = TRUE)
  }
})

test_that("kaçırılan ters tırnak düzyazıyı kapatmaz, çok satırlı kod aynen kalır", {
  girdi <- "Önce\\nİşaret: \\`\\n- Sonra"
  expect_identical(.msg_env$mb_mesaj_satirlari(girdi), "Önce\nİşaret: \\`\n- Sonra")
  expect_identical(.msg_env$mb_mesaj_satirlari("a\\\\nb"), "a\\\\nb")
  for (cit in c("~~~", "```")) {
    govde <- paste0('işaret = "', cit, '"\nmetin = "İş\\nb"')
    ileti <- paste0(cit, "python\n", govde, "\n", cit)
    expect_identical(.msg_env$mb_mesaj_satirlari(ileti), ileti)
    for (isle in list(.msg_env$process_message_content, .msg_env$parse_ai_response_robustly)) {
      sonuc <- if (identical(isle, .msg_env$process_message_content)) isle(ileti, "ai") else isle(ileti)
      belge <- xml2::read_html(sonuc$html, encoding = "UTF-8")
      expect_identical(trimws(xml2::xml_text(xml2::xml_find_first(belge, "//textarea | //code"))), govde)
      expect_match(isle(girdi)$html, "<li>Sonra", fixed = TRUE)
    }
  }
})

test_that("eski kodun komutları ayrılır, kopyalanan metinde tırnak içi kaçış korunur", {
  eski <- 'Örnek\\n```python\\nx = 1\\nprint(x)\\nprint("a\\nb")\\n```\\nBitti'
  for (isle in list(.msg_env$process_message_content, .msg_env$parse_ai_response_robustly)) {
    belge <- xml2::read_html(isle(eski)$html, encoding = "UTF-8")
    expect_identical(xml2::xml_text(xml2::xml_find_first(belge, "//textarea")), 'x = 1\nprint(x)\nprint("a\\nb")')
  }
})

test_that("çit uzunluğu ve liste girintisi kopyalanan kodun sınırını bozmaz", {
  for (isle in list(.msg_env$process_message_content, .msg_env$parse_ai_response_robustly)) {
    for (girdi in c('Örnek\n```r\n1 + 2\n````\n**Sonuç**',
                     '1. Örnek\n\n    ```r\n    1 + 2\n    ```\n\n**Sonuç**')) {
      sonuc <- isle(girdi)
      expect_true(sonuc$has_code)
      belge <- xml2::read_html(sonuc$html, encoding = "UTF-8")
      expect_identical(xml2::xml_text(xml2::xml_find_first(belge, "//textarea")), "1 + 2")
      expect_identical(xml2::xml_text(xml2::xml_find_first(belge, "//strong")), "Sonuç")
    }
    govde <- '  x <- "A\\n\\nB"\n```\n  print(x)'
    sonuc <- isle(paste0('````r\n', govde, '\n````'))
    expect_identical(xml2::xml_text(xml2::xml_find_first(xml2::read_html(sonuc$html), '//textarea')), govde)
  }
})

test_that("eski yorum kesmeleri komutu gizlemez ve satır içi çift kaçış korunur", {
  ornek <- 'Önce\\nÖrnek: `print("A\\n\\nB")` kullanın.\\nSonra'
  expect_identical(.msg_env$mb_mesaj_satirlari(ornek), 'Önce\nÖrnek: `print("A\\n\\nB")` kullanın.\nSonra')
  kod <- "# Don't change this setting\nprint(123)\n# It's done"
  eski <- gsub("\n", "\\n", paste0('Örnek\n```python\n', kod, '\n```\nSonra'), fixed = TRUE)
  belge <- xml2::read_html(.msg_env$process_message_content(eski, 'ai')$html)
  expect_identical(xml2::xml_text(xml2::xml_find_first(belge, '//textarea')), kod)
  expect_identical(.msg_env$mb_mesaj_satirlari('Örnek\n\n    x = "A\\nB"'), 'Örnek\n\n    x = "A\\nB"')
})

test_that("eski girintili kodda dize içindeki kaçışlar bloğu bölmez", {
  tek <- "Örnek\\n```r\\n'a\\nb'\\n```\\nSonra"
  expect_identical(.msg_env$mb_mesaj_satirlari(tek), "Örnek\n```r\n'a\\nb'\n```\nSonra")
  kod <- 'x <- "A\\n\\nB"\nstopifnot(identical(x, "A\\n\\nB"))'
  eski <- 'Örnek\\n\\n    x <- "A\\n\\nB"\\n    stopifnot(identical(x, "A\\n\\nB"))\\n\\nBitti'
  for (isle in list(.msg_env$process_message_content, .msg_env$parse_ai_response_robustly)) {
    belge <- xml2::read_html(isle(eski)$html, encoding = "UTF-8")
    kopya <- xml2::xml_text(xml2::xml_find_first(belge, "//textarea"))
    expect_identical(kopya, kod)
    expect_length(parse(text = kopya), 2L)
    expect_identical(xml2::xml_text(xml2::xml_find_first(belge, "(//p)[last()]")), "Bitti")
  }
})

test_that("eski ayırıcılar satır içi kodu ve kapanış çitini bozmaz", {
  satirlar <- .msg_env$mb_mesaj_satirlari
  ornek <- "Örnek: \x60\x60\x60x\x60\x60y\\nz\x60\x60\x60 yazın."
  expect_identical(satirlar(ornek), ornek)
  for (on in c("", "f", "r")) {
    kod <- paste0("print(", on, "'A\\nB')")
    expect_identical(satirlar(paste("Örnek", "~~~python", kod, "~~~", "Sonra", sep = "\\n")),
                     paste("Örnek", "~~~python", kod, "~~~", "Sonra", sep = "\n"))
  }
  for (satir in list(c("~~~python", 'x = 27 # 27" ekran', "print(x)", "~~~", 'Son "x"'),
                     c("~~~vb", "' Başla", "A.Clear", "' Bitti", "~~~"))) {
    expect_identical(satirlar(paste(satir, collapse = "\\n")), paste(satir, collapse = "\n"))
  }
})

# -----------------------------------------------------------------------------
# Analiz künyesi
# -----------------------------------------------------------------------------

test_that("analiz künyesi gövdeden ayrı, kaçışlı bir blokta gösterilir", {
  skip_if_not_installed("commonmark")

  metin <- paste0(
    "Toplam **12** kayıt var.",
    "\n\n---\n**Analiz Kaynağı**\nGeciken <b>İşler</b> · 12 kayıt\nFiltre uygulanmadı.\n"
  )
  html <- .sessiz(.msg_env$process_message_content(metin, "ai"))$html

  expect_true(grepl("<div class=\"analiz-kaynagi\">", html, fixed = TRUE))
  expect_true(startsWith(html, "<p>Toplam <strong>12</strong> kayıt var.</p>"))
  expect_false(grepl("<hr", html, fixed = TRUE))
  # Veri kaynaklı ad ham HTML üretemez.
  expect_true(grepl("&lt;b&gt;İşler&lt;/b&gt;", html, fixed = TRUE))

  expect_false(grepl("<b>İşler</b>", html, fixed = TRUE))

  # Kullanıcı mesajı ve künyesiz cevap olduğu gibi kalır.
  for (tur in c("user", "ai")) {
    ornek <- if (identical(tur, "user")) metin else "Bölüm\n\n---\n\nDevam"
    html <- .sessiz(.msg_env$process_message_content(ornek, tur))$html
    expect_false(grepl("analiz-kaynagi", html, fixed = TRUE), info = tur)
    expect_match(html, if (tur == "user") "Analiz Kaynağı" else "Devam", fixed = TRUE)
  }
})

test_that("cevap künye başlığını alıntılarsa yalnızca son blok künye sayılır", {
  sinir <- "\n\n---\n**Analiz Kaynağı"
  parca <- .msg_env$mb_analiz_kunyesi_ayir(
    paste0("Alıntı:", sinir, "** eski\nDevam metni", sinir, "**\nYeni · 3 kayıt\n")
  )
  expect_identical(parca$govde, paste0("Alıntı:", sinir, "** eski\nDevam metni"))
  expect_identical(parca$kunye, "**Analiz Kaynağı**\nYeni · 3 kayıt\n")
  expect_null(.msg_env$mb_analiz_kunyesi_ayir("Künye yok"))
  expect_null(.msg_env$mb_analiz_kunyesi_ayir(""))
})

test_that("kod örneğindeki analiz başlığı künye oluşturmaz", {
  for (cit in c("~~~", strrep(intToUtf8(96L), 3L))) {
    ornek <- paste0(cit, "text\nÖrnek\n\n---\n**Analiz Kaynağı**\nSahte\n", cit)
    expect_null(.msg_env$mb_analiz_kunyesi_ayir(ornek))
  }
})

test_that("kayıt sonrası satır sonu kırpılan iki analiz künyesi de ayrı gösterilir", {
  for (baslik in c("Analiz Kaynağı", "Analiz Kaynağı (Derin Analiz)")) {
    metin <- paste0("Yanıt\n\n---\n**", baslik, "**\nAlfa · 2 kayıt\nFiltre uygulanmadı.\n")
    for (x in c(metin, trimws(metin))) {
      html <- .sessiz(.msg_env$process_message_content(x, "ai"))$html
      expect_match(html, 'class="analiz-kaynagi"', fixed = TRUE)
    }
  }
})
