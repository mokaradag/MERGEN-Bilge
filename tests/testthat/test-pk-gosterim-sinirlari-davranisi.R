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
  olgu <- list(column = "Tutar", aggregation = "sum", value = NULL, status = e$PK_FACT_EMPTY)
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
  v <- e$.pk_csv_prepare(data.frame(x = c(0.1, 1e15, -Inf, NA, 1234.5)))$x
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
