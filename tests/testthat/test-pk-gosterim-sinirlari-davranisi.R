# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-gosterim-sinirlari-davranisi.R
# Açıklama: Yanıtta, takip adlarında ve dışa aktarılan dosyada görünen değerin
#           kaynak değerle aynı kaldığını sınar.
# ==============================================================================

testthat::local_edition(3)

.gosterim_ortami <- function(...) {
  e <- new.env(parent = globalenv())
  e$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (d in c("ascii_tokens", "config", "text_turkish", "query_meta_schema", "query_meta_access", "prompt_budget",
              "result_size", "fact_reference", "fact_reference_scan", "precision", "filter_compile", "filter_focus", "packet_stats",
              "packet_context_facts", "packet_keys", "analysis_packet", "packet_highlights", "packet_render",
              "numeric_provenance", "answer_compose", "answer_facts_summary", "provenance", ...)) {
    source(file.path(resolve_repo_root_for_tests(), "R", paste0("helpers_pk_", d, ".R")), encoding = "UTF-8", local = e)
  }
  e
}

test_that("kesim noktası geri çekilince başka bir adı bölmez", {
  e <- .gosterim_ortami()
  e$mergen_stream_text_char_limit <- function(...) 20L
  olgular <- lapply(c("Central Office", "Office expansion"), function(x) list(display = x))
  kesik <- e$.pk_answer_cap("Central Office expansion is complete.", olgular)
  expect_identical(kesik, e$.PK_ANSWER_CAP_NOTE)
  # Tek ad bölünecekse önceki metin korunur.
  kesik <- e$.pk_answer_cap("Bölge Central Office expansion", olgular[2])
  expect_true(startsWith(kesik, "Bölge Central"))
  expect_false(grepl("Office", kesik, fixed = TRUE))
})

test_that("temizlenince boş kalan gösterim değer sayılmaz ve kesmeyi bozmaz", {
  e <- .gosterim_ortami()
  bos <- list(display = "{}")
  expect_true(is.na(e$pk_fact_display_value(bos)))
  expect_identical(e$pk_fact_display_value(list(display = " {A} ")), "A")
  e$mergen_stream_text_char_limit <- function(...) 10L
  expect_match(e$.pk_answer_cap("bir iki uzunca bir metin", list(bos)), "^bir iki")
})

test_that("64 bit değer öne çıkan kayıtta basamağını ve birimini birlikte taşır", {
  skip_if_not_installed("bit64")
  e <- .gosterim_ortami()
  buyuk <- bit64::as.integer64("9007199254740993")
  expect_identical(e$pk_fmt_number(buyuk, NULL, "TL"), "9.007.199.254.740.993 TL")
  expect_identical(e$pk_fmt_number(-buyuk, 2L, "TL"), "-9.007.199.254.740.993,00 TL")
  veri <- data.frame(Ad = "Alfa")
  veri$Tutar <- buyuk
  olgu <- e$.pk_highlight_fact(veri, 1L, "Tutar", list(role = "measure", unit = "TL"), "k", NULL)
  expect_identical(olgu$display, "9.007.199.254.740.993 TL")
  # Sınırın altındaki satır da aynı biçimi kullanır.
  veri$Tutar <- bit64::as.integer64("1500")
  olgu <- e$.pk_highlight_fact(veri, 1L, "Tutar", list(role = "measure", unit = "TL"), "k", NULL)
  expect_match(olgu$display, "^1\\.500(,0+)? TL$")
})

test_that("ad kenarındaki boşluk takipte eşleşmeyi bozmaz", {
  e <- .gosterim_ortami()
  olgu <- e$pk_record_name_facts(list("ANKA "), "tablo")[[1]]
  expect_identical(olgu$display, "ANKA")
  expect_identical(olgu$display, e$pk_fact_display_value(olgu))
})

test_that("sayısal kimlik sütunu da görünen adlar arasına metadata ile girer", {
  e <- .gosterim_ortami()
  veri <- data.frame(Sicil = c(101, 102), Oran = c(0.5, 0.75), Grup = c("A", "B"))
  meta <- list(column_meta = list(Sicil = list(role = "id"), Oran = list(role = "measure")))
  adlar <- e$pk_compose_visible_names(list(mode = "inline_table"), veri, meta)
  expect_identical(unname(unlist(adlar[[1]])), c("101", "A"))
})

test_that("yıl ve sekiz haneli tarih kodu gün sayısı gibi çevrilmez", {
  e <- .gosterim_ortami()
  etiket <- function(x) e$.pk_hucre_etiketi(x, list(role = "date"))
  expect_identical(etiket(2024), "2024")
  expect_identical(etiket(20240115L), "20240115")
  expect_identical(etiket(45000), "45000")
  expect_identical(etiket(19723), "2024-01-01")
})

test_that("en yüksek ve en düşük başlıkları önceki maddeden ayrılır", {
  e <- .gosterim_ortami()
  ad <- function(x) list(display = x)
  kayit <- function(x) list(names = list(ad(x)), facts = list())
  paket <- list(highlights = list(sections = list(en_yuksek = list(kayit("A"), kayit("B")),
                                                  en_dusuk = list(kayit("Y"), kayit("Z")))))
  olgu <- list(fact_id = "m1", column = "Gecikme", label = "Gecikme", aggregation = "sum", kind = "measure",
               status = "ok", value = 5, display = "5", primary = TRUE)
  satir <- strsplit(e$pk_compose_facts_summary(list(olgu), packet = paket), "\n", fixed = TRUE)[[1]]
  for (baslik in c("En yüksek kayıtlar:", "En düşük kayıtlar:")) {
    yer <- match(baslik, satir)
    expect_false(is.na(yer))
    expect_identical(satir[yer + c(-1L, 1L)], c("", ""))
  }
  # Genel değerler en düşük kayıtların devamı değildir.
  expect_identical(satir[match("- Z", satir) + 1L], "")
  expect_true(any(startsWith(satir, "- Gecikme")))
})

test_that("üretilemeyen genel toplam sıfır gözlem gibi bildirilmez", {
  e <- .gosterim_ortami()
  veri <- data.frame(G = c("A", "B"), Tutar = c(1, 2))
  attr(veri, "pk_finite") <- list(Tutar = c(2L, 1L))
  attr(veri, "pk_rows") <- c(2L, 2L)
  olgu <- list(column = "Tutar", aggregation = "sum", value = NULL, status = e$PK_FACT_NO_FINITE)
  sonuc <- e$.pk_toplam_olgulari(list(olgu), veri)[[1]]
  expect_identical(sonuc$status, e$PK_FACT_NOT_FINITE_RESULT)
  expect_equal(sonuc$n_finite, 3)
  expect_equal(sonuc$n_excluded, 1)
  # Gerçekten gözlem yoksa önceki durum korunur.
  attr(veri, "pk_finite") <- list(Tutar = c(0L, 0L))
  expect_identical(e$.pk_toplam_olgulari(list(olgu), veri)[[1]]$status, olgu$status)
})

test_that("künyedeki tarih sınırı süzme adımının kullandığı sınırdır", {
  e <- .gosterim_ortami()
  yaz <- function(op, ...) e$.pk_footer_filter_text(list(column = "Bitis", operation = op, values = c(...)))
  # Katı üst sınırda yalnız tarih, günün başıdır; saatli değer daha geniştir.
  expect_match(yaz("less_than", "2025-06-01", "2025-06-01 10:00:00"), "10:00", fixed = TRUE)
  expect_false(grepl("10:00", yaz("less_or_equal", "2025-06-01", "2025-06-01 10:00:00"), fixed = TRUE))
  expect_match(yaz("greater_than", "2025-06-01", "2025-06-01 10:00:00"), "10:00", fixed = TRUE)
  expect_false(grepl("10:00", yaz("greater_or_equal", "2025-06-01", "2025-06-01 10:00:00"), fixed = TRUE))
  # Künyenin seçtiği sınır tek başına da aynı satırları bırakır.
  an <- as.POSIXct(c("2025-05-31 23:00:00", "2025-06-01 09:00:00", "2025-06-01 11:00:00"), tz = "UTC")
  maske <- function(op, v) e$.pk_filter_mask_posix(an, list(operation = op, values = v))
  sinir <- c("2025-06-01", "2025-06-01 10:00:00")
  expect_identical(maske("less_than", sinir), maske("less_than", sinir[2]))
  expect_identical(maske("greater_than", sinir), maske("greater_than", sinir[2]))
  # Eksik değer künyeyi düşürmez.
  expect_match(yaz("in", NA, "5"), "5", fixed = TRUE)
})

test_that("CSV yalnız büyük sayıyı uzun yazar, eksi sonsuz formül sayılmaz", {
  e <- .gosterim_ortami("export_plan", "export_csv")
  v <- e$.pk_csv_prepare(data.frame(x = c(0.1, 1e15, -Inf, NA, 1234.5), y = 1))$x
  expect_identical(v, c("0.1", "1000000000000000", "'-Inf", NA, "1234.5"))
  # Sonsuz tek başına sütunu metne çevirmez.
  expect_type(e$.pk_csv_prepare(data.frame(x = c(1, Inf)))$x, "double")
})

test_that("çok ögeli ondalık bildirimi çalışma kitabını düşürmez", {
  e <- .gosterim_ortami("export_plan", "export_csv", "export_workbook")
  expect_identical(e$.pk_export_number_format(list(decimals = c(2L, 3L))), "#,##0.00")
  expect_null(e$.pk_export_number_format(list(decimals = integer())))
})

test_that("sondaki boş kayıt çalışma kitabını reddettirmez, eksik dolu kayıt reddettirir", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")
  e <- .gosterim_ortami("export_plan", "export_csv", "export_workbook", "export_xlsx", "export_serve")
  e$.pk_export_formatted_available <- function() FALSE
  for (veri in list(data.frame(Proje = c("A", ""), Butce = c(1, NA)), data.frame(Proje = c("A", NA)))) {
    sonuc <- e$pk_export_build(veri, base_name = "sentetik", dir = withr::local_tempdir(), format = "xlsx")
    expect_identical(sonuc$status, "ok")
  }
  yol <- withr::local_tempfile(fileext = ".xlsx")
  sayfalar <- list(Veri = data.frame(Proje = "A"), Ek1 = data.frame(x = 1), Ek2 = data.frame(x = 1))
  names(sayfalar)[2:3] <- c(e$PK_EXPORT_SUMMARY_SHEET, e$PK_EXPORT_INFO_SHEET)
  writexl::write_xlsx(sayfalar, yol)
  plan <- list(parts = list(list(sheet = "Veri")))
  expect_true(e$pk_export_verify_file(yol, plan, sayfalar)$ok)
  sayfalar$Veri <- data.frame(Proje = c("A", "B"))
  expect_false(e$pk_export_verify_file(yol, plan, sayfalar)$ok)
})

test_that("kayan nokta artığı basılmaz, gerçek kesir ve eksi işareti doğru görünür", {
  e <- .gosterim_ortami()
  yaz <- function(x, ...) e$pk_fmt_number(x, ...)
  expect_identical(yaz(0.1 + 0.2 + 2.7), "3")
  expect_identical(yaz(1000000.1 * 10), "10.000.001")
  expect_identical(yaz(0.004), "0,00")
  expect_identical(yaz(2.004), "2,00")
  expect_identical(yaz(1.5), "1,50")
  expect_identical(yaz(123456789012.01), "123.456.789.012,01")
  # Sıfıra yuvarlanan eksi değer "-0" olmaz.
  for (v in list(yaz(-0.001), yaz(-0.004, 2L), yaz(-0, 0L), yaz(-0.4, 0L))) expect_false(startsWith(v, "-"))
  expect_identical(yaz(-0.006, 2L), "-0,01")
})

test_that("toplamı üretilemeyen ölçüde bilinen neden korunur", {
  e <- .gosterim_ortami()
  veri <- data.frame(G = c("A", "B"), Tutar = c(1, 2))
  attr(veri, "pk_finite") <- list(Tutar = c(2L, 1L))
  attr(veri, "pk_rows") <- c(2L, 2L)
  for (durum in c(e$PK_FACT_PRECISION_UNKNOWN, e$PK_FACT_NO_FINITE)) {
    sonuc <- e$.pk_toplam_olgulari(list(list(column = "Tutar", aggregation = "sum", value = NULL, status = durum, note = "neden")), veri)[[1]]
    expect_identical(sonuc$status, if (durum == e$PK_FACT_NO_FINITE) e$PK_FACT_NOT_FINITE_RESULT else durum)
    expect_identical(sonuc$note == "neden", durum != e$PK_FACT_NO_FINITE)
  }
})

test_that("büyük sayı künyede ve takip kapsamında bilimsel yazılmaz", {
  e <- .gosterim_ortami("query_selection_scope")
  f <- list(column = "Butce", operation = "greater_than", values = 3e9)
  expect_match(e$.pk_footer_filter_text(f), "3000000000", fixed = TRUE)
  expect_match(e$.pk_scope_filter(list(f)), '"3000000000"', fixed = TRUE)
  expect_match(e$.pk_footer_filter_text(list(column = "Butce", operation = "exact_match", value = 1e5)), "100000", fixed = TRUE)
  # Modelin sayı olarak verdiği değer süzme adımına da düz yazıyla ulaşır.
  expect_identical(unlist(e$pk_filter_normalize_leaf(list(column = "Butce", operation = "greater_than", value = 3e9))$values), "3000000000")
  # Birlikte verilen sınırlardan yürürlükteki gösterilir, ayırt edilemeyen iki dev sayı birlikte yazılır.
  yaz <- function(op, ...) e$.pk_footer_filter_text(list(column = "X", operation = op, values = c(...)))
  expect_match(yaz("greater_than", "5", "40"), ": 5$|5\"?$")
  dev <- yaz("less_than", "9007199254740992", "9007199254740993")
  expect_match(dev, "9007199254740992", fixed = TRUE)
  expect_match(dev, "9007199254740993", fixed = TRUE)
})

test_that("iki türlü okunabilen sayı ve tarih tahmin edilmez", {
  e <- .gosterim_ortami()
  sayi <- function(v) e$.pk_filter_mask_numeric(c(50, 100, 150000), list(operation = "greater_than", values = v))
  for (belirsiz in c("100.000", "1.234", "-10.500", "+10.500")) expect_null(sayi(belirsiz))
  expect_identical(sayi("100000"), c(FALSE, FALSE, TRUE))
  for (acik in c("0.125", "1.5", "99.9999", "1234.567", "100.00")) expect_type(sayi(acik), "logical")
  gun <- as.Date(c("2024-03-14", "2024-03-16"))
  an <- as.POSIXct(c("2024-03-14 10:00", "2024-03-16 10:00"), tz = "UTC")
  for (yanlis in c("15/03/2024", "15-03-2024")) {
    yaprak <- list(operation = "greater_than", values = yanlis)
    expect_null(e$.pk_filter_mask_date(gun, yaprak))
    expect_null(e$.pk_filter_mask_posix(an, yaprak))
  }
  yaprak <- list(operation = "greater_than", values = "2024-03-15")
  expect_identical(e$.pk_filter_mask_date(gun, yaprak), c(FALSE, TRUE))
  expect_identical(e$.pk_filter_mask_posix(an, yaprak), c(FALSE, TRUE))
  # Uygulanamayan koşul sessizce kaybolmaz.
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_filter_group.R"), encoding = "UTF-8", local = e)
  sonuc <- e$pk_filter_compile(data.frame(Tutar = c(50, 150000)), list(list(column = "Tutar", operation = "greater_than", value = "100.000")))
  expect_gte(length(sonuc$dropped), 1L)
})

test_that("genel değerler son ucun maddelerine karışmaz", {
  skip_if_not_installed("commonmark")
  e <- .gosterim_ortami()
  kayit <- function(x) list(names = list(list(display = x)), facts = list())
  paket <- list(highlights = list(sections = list(en_yuksek = list(kayit("A"), kayit("B")), en_dusuk = list(kayit("Y"), kayit("Z")))))
  olgu <- list(fact_id = "m1", column = "Gecikme", label = "Gecikme", aggregation = "sum", kind = "measure",
               status = "ok", value = 5, display = "5", primary = TRUE)
  html <- commonmark::markdown_html(e$pk_compose_facts_summary(list(olgu), packet = paket))
  listeler <- strsplit(html, "<ul>", fixed = TRUE)[[1]]
  expect_length(listeler, 4L)
  expect_match(listeler[3], "Genel değerler:", fixed = TRUE)
  expect_match(listeler[4], "Gecikme", fixed = TRUE)
  # Uç kayıt yoksa gereksiz başlık açılmaz.
  expect_false(grepl("Genel değerler", e$pk_compose_facts_summary(list(olgu)), fixed = TRUE))
})

test_that("tablodaki adın köşeli ayracı ve işareti kaynaktaki gibi görünür", {
  skip_if_not_installed("commonmark")
  e <- .gosterim_ortami()
  for (ad in c("Faz [A] (1)", "Kod `x`", "Önemli *not*", "[ad](http://ornek.test)")) {
    tablo <- e$pk_compose_markdown_table(data.frame(Ad = ad, Tutar = 1))
    metin <- if (is.list(tablo)) tablo[[1]] else tablo
    html <- commonmark::markdown_html(metin, extensions = TRUE)
    expect_false(grepl(">ad</a>|<code>|<em>", html))
    gorunen <- xml2::xml_text(xml2::xml_find_first(xml2::read_html(html), "//td[1]"))
    expect_identical(gorunen, ad)
  }
})

test_that("kesilen sütun, CSV nedeni ve kod içindeki ad kullanıcıya doğru anlatılır", {
  e <- .gosterim_ortami()
  genis <- as.data.frame(as.list(stats::setNames(1:13, paste0("S", 1:13))))
  yaz <- function(...) paste(unlist(e$pk_compose_markdown_table(genis, max_cols = 8L, ...)), collapse = "\n")
  expect_match(yaz(), "13 sütunun ilk 8 sütunu gösteriliyor", fixed = TRUE)
  neden <- "Sonuç Excel dosyası için çok büyük olduğundan CSV olarak hazırlandı."
  dosya <- list(name = "veri.csv", path = "yok.csv", format = "csv", rows = 3L, cols = 2L)
  expect_match(e$pk_compose_attachment_card(list(status = "csv_fallback", message = neden, files = list(dosya))), neden, fixed = TRUE)
  expect_false(grepl("hazırlandı", e$pk_compose_attachment_card(list(status = "ok", message = neden, files = list(dosya))), fixed = TRUE))
  skip_if_not_installed("commonmark")
  olgu <- e$pk_record_name_facts(list("Plan [A]"), "tablo")[[1]]
  metin <- e$pk_numeric_provenance_validate(paste0("Proje `", e$pk_fact_reference_token(olgu$fact_id), "` önde."), list(olgu))$kept
  expect_identical(trimws(commonmark::markdown_text(metin)), "Proje Plan [A] önde.")
})

test_that("harf taşımayan ada başka birim yapıştırılamaz", {
  e <- .gosterim_ortami()
  coz <- function(ad, ek) {
    olgu <- e$pk_record_name_facts(list(ad), "tablo")[[1]]
    e$pk_numeric_provenance_validate(paste0("Kayıt ", e$pk_fact_reference_token(olgu$fact_id), ek, " görünüyor."), list(olgu))
  }
  expect_gt(coz("2026", " TL")$trust, 0L)
  expect_identical(coz("2026", "")$trust, 0L)
  expect_identical(coz("Plan 2026", " TL")$trust, 0L)
})
