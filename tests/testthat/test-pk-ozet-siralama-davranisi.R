# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-ozet-siralama-davranisi.R
# Açıklama: Özet tablosu, analiz paketi, yedek yanıt ve dışa aktarımın aynı
#           sıralamayı, eksiklik kuralını ve gösterimi kullandığını sınar.
# ==============================================================================

testthat::local_edition(3)

.ozet_env <- function() {
  e <- new.env(parent = globalenv())
  e$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (d in c("ascii_tokens", "config", "text_turkish", "query_meta_schema", "query_meta_access", "prompt_budget", "result_size",
              "fact_reference", "fact_reference_scan", "precision", "filter_focus", "packet_stats",
              "packet_context_facts", "packet_keys", "analysis_packet", "packet_highlights", "packet_render",
              "filter_compile", "filter_policy", "analysis_filters", "analysis_filters_v2", "numeric_provenance",
              "answer_compose", "answer_facts_summary", "export_csv", "export_plan", "analysis_result")) {
    source(file.path(resolve_repo_root_for_tests(), "R", paste0("helpers_pk_", d, ".R")), encoding = "UTF-8", local = e)
  }
  e
}

.olcu <- function(...) utils::modifyList(list(role = "measure", additive = TRUE), list(...))

# Talimatı gerçek filtre, özet ve paket yolundan geçirir.
.ozet_calistir <- function(e, veri, talimat, sutunlar = list()) {
  sorgu <- list(id = "s", name = "Sentetik", meta = list(column_meta = sutunlar))
  talimat$focus <- e$pk_filter_focus(talimat, veri)
  utils::capture.output(tablo <- e$pk_apply_row_filters_v2(veri, talimat, sorgu))
  karar <- attr(tablo, "pk_filter_v2")
  ozet <- if (is.data.frame(karar$summary)) karar$summary else tablo
  paket <- if (!identical(karar$action, "refuse")) e$pk_packet_build(ozet, sorgu, list(
    focus = karar$focus, aggregation = karar$aggregation %||% karar$summary_kind,
    authorized_rows = nrow(veri), filtered_rows = nrow(veri)))
  list(karar = karar, ozet = ozet, paket = paket, sorgu = sorgu)
}

test_that("eşit toplamlar tabloda ve pakette aynı sırada gelir", {
  e <- .ozet_env()
  veri <- data.frame(Ekip = c("A", "B", "B"), Tutar = c(10, 5, 5))
  for (d in list(veri, veri[3:1, ])) for (yon in c("asc", "desc")) {
    s <- .ozet_calistir(e, d, list(aggregation = "sum", group_column = "Ekip",
                                   focus_columns = "Tutar", order = yon), list(Tutar = .olcu()))
    expect_match(s$paket$groups$top[[1]]$group, s$ozet$Ekip[1], fixed = TRUE)
    expect_equal(s$paket$groups$tie_count, 2)
  }
})

test_that("genel toplam taşsa da geçerli grup toplamları korunur", {
  skip_if_not_installed("bit64")
  e <- .ozet_env()
  veri <- data.frame(Ekip = c("A", "B"))
  veri$Tutar <- bit64::as.integer64(rep("5000000000000000000", 2))
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Ekip", focus_columns = "Tutar"),
                      list(Tutar = .olcu()))
  expect_length(s$karar$aggregation_error, 0L)
  expect_identical(as.character(s$ozet$Tutar), rep("5000000000000000000", 2))
  expect_match(paste(s$karar$disclosures, collapse = " "), "Genel toplam sayısal sınırı aştığı")
  # Tek grup sınırı aşarsa özet yine reddedilir.
  veri$Ekip <- "A"
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Ekip", focus_columns = "Tutar"),
                      list(Tutar = .olcu()))
  expect_match(s$karar$aggregation_error, "taşma")
})

test_that("tam sayı toplamları kayıpsız sıralanır", {
  skip_if_not_installed("bit64")
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "A", "B"))
  veri$Tutar <- bit64::as.integer64(c("9007199254740993", "1", "9007199254740995"))
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "G", focus_columns = "Tutar",
                                    order = "desc"), list(Tutar = .olcu()))
  expect_identical(s$ozet$G, c("B", "A"))
  expect_match(s$paket$groups$top[[1]]$group, "B", fixed = TRUE)
  expect_null(s$paket$groups$ranking_warning)
  yedek <- e$pk_compose_facts_summary(s$paket$facts, packet = s$paket)
  # Bulunamayan grup -1 döndürür ve sıra denetimini boşuna geçirirdi.
  for (g in c("G=\"A\"", "G=\"B\"")) expect_true(grepl(g, yedek, fixed = TRUE), info = g)
  expect_lt(regexpr("G=\"B\"", yedek, fixed = TRUE), regexpr("G=\"A\"", yedek, fixed = TRUE))
})

test_that("özette kalmayan sıralama sütununun yönü başka ölçüye geçmez", {
  e <- .ozet_env()
  veri <- data.frame(Ekip = c("A", "B"), Bitis = as.Date(c("2024-01-01", "2025-01-01")), Saat = c(20, 5))
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Ekip",
    focus_columns = c("Bitis", "Saat", "Ekip"), order = "asc"), list(Saat = .olcu(), Bitis = list(role = "date")))
  expect_identical(s$ozet$Ekip, c("A", "B"))
  expect_equal(s$ozet$Saat, c(20, 5))
  expect_true(s$karar$focus$unsorted)
  expect_match(paste(s$karar$disclosures, collapse = " "), "istenen sütuna göre sıralanamadı")
})

test_that("grup adından sonra gelen eksik ölçünün yerine başka ölçü toplanmaz", {
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "B"), Tutar = c(1, 2))
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "G", focus_columns = c("G", "Butce")),
                      list(Tutar = .olcu()))
  expect_match(s$karar$aggregation_error, "ana ölçü doğrulanamadı")
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "G", focus_columns = c("G", "Tutar")),
                      list(Tutar = .olcu()))
  expect_length(s$karar$aggregation_error, 0L)
})

test_that("toplanamayan tek ölçüde kayıtlar korunur ve medyan açıklanır", {
  e <- .ozet_env()
  s <- .ozet_calistir(e, data.frame(Puan = c(10, 20)), list(aggregation = "sum", focus_columns = "Puan"),
                      list(Puan = .olcu(additive = FALSE)))
  expect_length(s$karar$aggregation_error, 0L)
  expect_equal(s$ozet$Puan, c(10, 20))
  expect_match(paste(s$karar$disclosures, collapse = " "), "Medyan: 15")
})

test_that("grup sayımı kayıt sayısına göre istenen yönde sıralanır", {
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "A", "B"))
  for (odak in list("Adet", NULL)) {
    s <- .ozet_calistir(e, veri, list(aggregation = "group_by", group_column = "G", focus_columns = odak, order = "asc"))
    expect_identical(s$ozet$G, c("B", "A"))
    expect_equal(s$paket$groups$top[[1]]$rows, 1)
  }
  # Kaynakta bulunmayan başka bir ad sayım sütunu yerine geçmez.
  expect_true(e$pk_filter_focus(list(aggregation = "group_by", group_column = "G", focus_columns = "Butce"), veri)$invalid_primary)
  # Boş ilk ad yönü silmez.
  odak <- e$pk_filter_focus(list(focus_columns = c("", "Tutar"), order = "asc"), data.frame(Tutar = 1:2))
  expect_identical(odak$order, "asc")
  expect_null(odak$invalid_primary)
})

test_that("tarih sırası geçersiz hücreden ve karma biçimden etkilenmez", {
  e <- .ozet_env()
  x <- c("31.01.2025", "02.02.2025", "bozuk")
  sira <- function(v, azalan) e$.pk_sira_indeksi(e$.pk_sira_anahtari(v, TRUE), azalan)
  expect_identical(sira(x, FALSE), c(1L, 2L, 3L))
  expect_identical(sira(x, TRUE), c(2L, 1L, 3L))
  expect_identical(sira(c("2025-01-01 05:30:00+03:00", "2025-01-01 04:00Z"), FALSE), 1:2)
  # Rolü belirtilmemiş sütunda değerlerin çoğu aynı biçimde tarihse tarih sırası geçerlidir.
  expect_identical(e$.pk_sira_indeksi(e$.pk_sira_anahtari(x), TRUE), c(2L, 1L, 3L))
  # Tarihler azınlıktaysa sütun metindir. Karma gün ve ay yazımı hiçbir sıraya çevrilmez.
  for (v in list(c("31.01.2025", "bozuk", "eksik"), c("10", "2", "kod"))) expect_type(e$.pk_sira_anahtari(v), "character")
  expect_true(all(is.na(e$.pk_sira_anahtari(c("31.01.2025", "2025-02-02")))))

  veri <- data.frame(Gun = rep(c("2025-01-02", "01.01.2025", "2025/01/03"), c(1, 7, 2)))
  for (yon in c("asc", "desc")) {
    s <- .ozet_calistir(e, veri, list(aggregation = "group_by", group_column = "Gun", focus_columns = "Gun",
                                      order = yon), list(Gun = list(role = "date")))
    ilk <- if (yon == "asc") "01.01.2025" else "2025/01/03"
    expect_identical(s$ozet$Gun[1], ilk)
    expect_match(s$paket$groups$top[[1]]$group, ilk, fixed = TRUE)
  }
  veri$Gun <- "bozuk"
  veri$Gun[1] <- "yok"
  s <- .ozet_calistir(e, veri, list(aggregation = "group_by", group_column = "Gun", focus_columns = "Gun",
                                    order = "asc"), list(Gun = list(role = "date")))
  expect_match(s$paket$groups$ranking_warning, "sıralama yapılamadı")
})

test_that("geçerli saat biçimleri kabul edilir, olanaksız saat reddedilir", {
  e <- .ozet_env()
  gecerli <- c("2025-01-01 05:30", "2025-01-01T05:30:00+03:00", "2025-01-01 05:30:00 +03:00",
               "01.01.2025 05:30", "2025/01/01 05:30:00", "2025-01-01T05:30:00.250Z")
  expect_identical(e$.pk_as_date_safe(gecerli), rep(as.Date("2025-01-01"), length(gecerli)))
  expect_identical(e$.pk_as_date_safe(c("2025-01-01", "2025-01-01 29:72:80")), as.Date(c("2025-01-01", NA)))

  veri <- data.frame(Ad = c("Alfa", "Beta"), Bitis = c("2025-01-01 05:30:00", "2025-01-01 00:00:00"))
  meta <- list(Bitis = list(role = "date"))
  p <- .ozet_calistir(e, veri, list(focus_columns = c("Bitis", "Ad")), meta)$paket
  metin <- e$.pk_render_highlights(p)
  expect_match(metin, "01.01.2025 05:30:00", fixed = TRUE)
  expect_false(grepl("00:00:00", metin, fixed = TRUE))
})

test_that("grup ve kategori etiketi aynı ölçeği ve eksiklik kuralını kullanır", {
  e <- .ozet_env()
  oran <- list(Oran = list(label = "Tamamlanma (%)", unit = "%", percent_scale = "fraction", role = "measure"))
  p <- .ozet_calistir(e, data.frame(Oran = c(0.5, 0.5, 0.75)),
                      list(aggregation = "group_by", group_column = "Oran"), oran)$paket
  expect_match(e$.pk_render_groups(p), "50 %", fixed = TRUE)
  kategori <- e$.pk_render_categorical(p)
  expect_match(kategori, "50 %", fixed = TRUE)
  expect_false(grepl("0.5", kategori, fixed = TRUE))

  p <- e$pk_packet_build(data.frame(Oran = NaN, Adet = 3L), list(meta = list()),
                         list(aggregation = "group_by", filtered_rows = 3L))
  expect_equal(p$categorical[[1]]$missing, 3)
  expect_length(p$categorical[[1]]$top, 0L)
  p <- e$pk_packet_build(data.frame(Oran = "NaN", Adet = 3L), list(meta = list()),
                         list(aggregation = "group_by", filtered_rows = 3L))
  expect_identical(p$categorical[[1]]$top[[1]]$value, "NaN")

  gun <- data.frame(G = c(19723, 19754), Adet = c(3L, 5L))
  p <- e$pk_packet_build(gun, list(meta = list(column_meta = list(G = list(role = "date")))),
                         list(aggregation = "group_by", filtered_rows = 8L))
  expect_match(e$.pk_render_groups(p), "2024-01-01", fixed = TRUE)
  expect_false(grepl("19723", e$pk_compose_facts_summary(p$facts, packet = p), fixed = TRUE))
})

test_that("eksi sıfır ayrı grup olmaz, yakın sayılar virgüllü ayarda da ayrılır", {
  e <- .ozet_env()
  expect_length(unique(e$.pk_join_key(data.frame(x = c(0, -0)), "x")), 1L)
  for (ayirac in c(".", ",")) {
    withr::local_options(list(OutDec = ayirac))
    p <- e$pk_packet_build(data.frame(Oran = c(0.7, 0.7000000000000001), Adet = c(2L, 3L)), list(meta = list()),
                           list(aggregation = "group_by", filtered_rows = 5L))
    expect_length(unique(vapply(p$groups$top, `[[`, character(1), "group")), 2L)
    expect_equal(vapply(p$categorical[[1]]$top, function(t) t$count, numeric(1)), c(3, 2))
  }
})

test_that("tekil sayım yalnız kayıt sayısı olarak özetlenir", {
  e <- .ozet_env()
  for (n in c(0L, 12L)) {
    s <- .ozet_calistir(e, data.frame(Ad = rep("x", n)), list(aggregation = "count"))
    expect_length(s$paket$facts, 1L)
    metin <- e$pk_compose_facts_summary(s$paket$facts, packet = s$paket)
    expect_match(metin, paste0("Kayıt sayısı: ", n), fixed = TRUE)
    expect_false(grepl("Medyan|En düşük|hesaplanamadı", metin))
    sayfa <- e$pk_export_summary_sheet(s$paket)
    expect_equal(nrow(sayfa), 1L)
    expect_equal(sayfa[[3]], n)
  }
})

test_that("öne çıkan kayıtlar uç, kimlik ve sabit ölçü kurallarını korur", {
  e <- .ozet_env()
  adlari <- function(p, uc) vapply(p$highlights$sections[[uc]], function(k) k$names[[1]]$display, character(1))
  veri <- data.frame(Ad = paste0("P", 1:12), Saat = c(rep(2L, 11), 10L))
  for (d in list(veri, veri[12:1, ])) for (yon in c("desc", "asc")) {
    if (yon == "asc") d$Saat <- -d$Saat
    p <- .ozet_calistir(e, d, list(focus_columns = c("Saat", "Ad"), order = yon), list(Saat = .olcu()))$paket
    expect_identical(adlari(p, if (yon == "desc") "en_yuksek" else "en_dusuk"), "P12")
  }

  ikiz <- data.frame(BolumNo = c(1, 1), ProjeNo = c(15, 16), Ad = "Alfa", Butce = c(100, 200))
  rol <- list(BolumNo = list(role = "id"), ProjeNo = list(role = "id"), Butce = .olcu())
  for (d in list(ikiz, ikiz[c(2, 1, 3, 4)])) {
    p <- .ozet_calistir(e, d, list(focus_columns = c("Butce", "Ad"), order = "desc"), rol)$paket
    etiket <- vapply(p$highlights$sections[[1]], function(k)
      paste(vapply(k$names, function(f) f$display, character(1)), collapse = " "), character(1))
    expect_identical(etiket, c("Alfa 16", "Alfa 15"))
  }

  for (n in 8:9) {
    d <- data.frame(Proje = paste0("P", seq_len(n)), Maliyet = 100 - seq_len(n),
                    BirimFiyat = c(42.5, NA, rep(42.5, n - 2)))
    p <- .ozet_calistir(e, d, list(focus_columns = c("Maliyet", "BirimFiyat", "Proje"), order = "desc"),
                        list(Maliyet = .olcu(), BirimFiyat = .olcu(additive = FALSE, unit = "TL")))$paket
    fiyat <- Filter(function(o) identical(o$column, "BirimFiyat") && identical(o$aggregation, "record_value"), p$highlights$facts)
    expect_gte(length(fiyat), 4L)
  }

  uzun <- data.frame(Ad = c(strrep("A", 150000), strrep("A", 150000), "Z"))
  p <- .ozet_calistir(e, uzun, list(focus_columns = "Ad", order = "asc"))$paket
  expect_lt(nchar(p$highlights$ties$facts[[1]]$display), 200L)
  expect_match(e$pk_packet_render(p)$text, "tie_count", fixed = TRUE)
})

test_that("büyük tutarların kuruşu gösterimde kaybolmaz", {
  e <- .ozet_env()
  expect_identical(e$pk_fmt_number(100000000.25, unit = "TL"), "100.000.000,25 TL")
  expect_identical(e$pk_fmt_number(100000000.49, unit = "TL"), "100.000.000,49 TL")
  expect_identical(e$pk_fmt_number(100000000), "100.000.000")
  expect_identical(e$pk_fmt_number(0.1 + 0.2 + 2.7), "3")
})

test_that("tek satırda hesaplanamayan ölçü ve daraltma notu doğru bildirilir", {
  e <- .ozet_env()
  p <- .ozet_calistir(e, data.frame(Maliyet = 10), list(focus_columns = "Maliyet"),
                      list(Maliyet = .olcu()))$paket
  metin <- e$.pk_render_facts(p)
  expect_match(metin, "Değer")
  expect_match(metin, "Standart sapma")

  veri <- data.frame(Ekip = c("A", "B", "A"), Tutar = 1:3, Not = strrep("uzun metin ", 300))
  p <- .ozet_calistir(e, veri, list(group_column = "Ekip", focus_columns = "Tutar"), list(Tutar = .olcu()))$paket
  tam <- e$pk_packet_render(p, budget = 0L)
  expect_match(tam$text, "### GRUP KIRILIMI", fixed = TRUE)
  expect_false(grepl("grup kirilimi DUSURULDU", tam$text, fixed = TRUE))
  p$focus$explicit_group <- FALSE
  expect_match(e$pk_packet_render(p, budget = 0L)$omitted, "grup kirilimi DUSURULDU", fixed = TRUE)
})

test_that("yedek yanıt uçları, eşitliği, kalan grupları ve eksik hesabı açıklar", {
  e <- .ozet_env()
  ozetle <- function(s) e$pk_compose_facts_summary(s$paket$facts, limit = 12L, packet = s$paket)

  veri <- data.frame(Proje = paste("Proje", LETTERS[1:12]), Gecikme = c(90, 75, 60, 55, 40, 33, 20, 12, 5, 3, 2, 1))
  metin <- ozetle(.ozet_calistir(e, veri, list(focus_columns = c("Gecikme", "Proje"), order = "desc"),
                                 list(Gecikme = .olcu())))
  yer <- vapply(c("En yüksek kayıtlar:", "Proje A", "En düşük kayıtlar:", "Proje L"),
                function(x) regexpr(x, metin, fixed = TRUE)[1], integer(1))
  expect_true(all(yer > 0))
  expect_false(is.unsorted(yer))

  veri <- data.frame(Ekip = sprintf("E%02d", 1:20), Tutar = c(50, 50, 18:1))
  metin <- ozetle(.ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Ekip",
    focus_columns = "Tutar", order = "desc"), list(Tutar = .olcu())))
  expect_match(metin, "İlk sırayı paylaşan grup sayısı: 2", fixed = TRUE)
  expect_match(metin, "8 grup daha gösterilmedi", fixed = TRUE)

  veri <- data.frame(Ekip = c("Alfa", "Beta"), Maliyet = c(5, NA))
  metin <- ozetle(.ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Ekip",
    focus_columns = "Maliyet"), list(Maliyet = .olcu())))
  expect_match(metin, "Maliyet: toplam hesaplanamadı, geçerli değer yok", fixed = TRUE)
  expect_false(grepl("URETILMEDI", metin, fixed = TRUE))

  veri <- data.frame(Puan = c(10, 90), Agirlik = c(-1, 1))
  metin <- ozetle(.ozet_calistir(e, veri, list(focus_columns = "Puan"), list(
    Puan = .olcu(additive = FALSE, aggregate = "weighted_mean", weight_by = "Agirlik"), Agirlik = .olcu())))
  expect_match(metin, "ağırlıklı ortalama hesaplanamadı, ağırlıklar geçersiz", fixed = TRUE)
})

test_that("filtre açıklaması VE ile VEYA bağlacını ayırır", {
  e <- .ozet_env()
  kosul <- function(baglac) list(
    list(column = "Yil", operation = "greater_than", value = "2020"),
    list(column = "Yil", operation = "less_than", value = "2025", logic = baglac),
    list(column = "Il", operation = "exact_match", value = "Ankara"))
  yaz <- function(f) {
    s <- e$pk_export_info_sheet(list(filters = f))
    s$Değer[s$Alan == "Uygulanan filtreler"]
  }
  expect_identical(yaz(kosul("or")), "Yil greater_than: 2020 VEYA Yil less_than: 2025; Il exact_match: Ankara")
  expect_identical(yaz(kosul("and")), "Yil greater_than: 2020 VE Yil less_than: 2025; Il exact_match: Ankara")
  uclu <- c(kosul("or")[1:2], list(list(column = "Yil", operation = "not_equals", value = "2010")))
  expect_identical(yaz(uclu), "(Yil greater_than: 2020 VEYA Yil less_than: 2025) VE Yil not_equals: 2010")
})

test_that("istem bütçesi aşılınca grup toplamları, filtre ve eşleşen kayıt korunur", {
  kok <- resolve_repo_root_for_tests()
  e <- .ozet_env()
  source(file.path(kok, "R/config_source_manifest.R"), encoding = "UTF-8", local = e)
  for (yol in grep("^R/helpers_pk_", e$source_manifest_runtime_paths, value = TRUE)) {
    source(file.path(kok, yol), encoding = "UTF-8", local = e)
    if (endsWith(yol, "helpers_pk_analysis_result.R")) break
  }
  veri <- data.frame(Bolge = rep(c("Ankara", "Izmir"), c(120, 80)), Ekip = sprintf("Ekip %02d", rep_len(1:15, 200)),
                     Butce = rep_len(1:15, 200) * 10)
  sorgu <- list(id = "s", name = "Sentetik", meta = list(column_meta = list(
    Bolge = list(role = "dimension", filterable = TRUE), Ekip = list(role = "dimension"), Butce = .olcu())))
  calistir <- function(tur, butce) {
    e$pk_prompt_char_budget <- function(...) butce
    talimat <- list(status = "ok", aggregation = tur, group_column = "Ekip", order = "desc",
                    focus_columns = if (tur == "sum") "Butce" else "Adet",
                    filters = list(list(column = "Bolge", operation = "exact_match", value = "Ankara")))
    talimat$focus <- e$pk_filter_focus(talimat, veri)
    utils::capture.output({
      x <- e$pk_apply_row_filters_v2(veri, talimat, sorgu)
      s <- e$.pk_result_v2(x, veri, sorgu, "Kaç kayıt var?", "summary", attr(x, "pk_filter_v2"), talimat, list(userData = new.env()))
    })
    s
  }
  # Sabit yük kadar yer ayrılır, pakete giderek daralan bir pay kalır.
  sabit <- nchar(calistir("sum", 120000L)$prompt_context)
  gorulen <- 0L
  for (tur in c("sum", "group_by")) for (pay in c(1500L, 2000L, 2500L, 3000L)) {
    s <- calistir(tur, sabit + pay)
    if (identical(s$type, "error_message")) {
      expect_match(s$content, "daraltır mısınız", fixed = TRUE)
      next
    }
    expect_lte(nchar(s$prompt_context) + nchar(s$user_context), sabit + pay)
    if (!grepl("bütçeye sığan ilk gruplar", s$user_context, fixed = TRUE)) next
    gorulen <- gorulen + 1L
    expect_match(s$user_context, "Ankara", fixed = TRUE)
    expect_match(s$user_context, "filtered_rows", fixed = TRUE)
    expect_match(s$user_context, if (tur == "sum") "Ekip 15" else "Ekip", fixed = TRUE)
  }
  expect_gt(gorulen, 1L)
  expect_identical(calistir("sum", sabit + 100L)$type, "error_message")
})

test_that("kaynakta Adet sütunu varken sayım yalnız ayrı alanla istenir", {
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "A", "B"), Adet = c(1, 1, 50))
  talimat <- list(aggregation = "group_by", group_column = "G", focus_columns = "Adet", order = "desc")
  expect_null(e$pk_filter_focus(talimat, veri)$count_order)
  s <- .ozet_calistir(e, veri, c(talimat, list(order_by_count = TRUE)))
  expect_true(s$karar$focus$count_order)
  expect_identical(s$ozet$G, c("A", "B"))
  # Alan metin olarak da gelebilir. Belirsiz değer sayım seçmez.
  expect_true(e$pk_filter_focus(c(talimat, list(order_by_count = " True ")), veri)$count_order)
  expect_null(e$pk_filter_focus(c(talimat, list(order_by_count = "belki")), veri)$count_order)
})

test_that("protokol kodları harf büyüklüğünden ve yerel ayardan etkilenmez", {
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "B"), Tutar = c(1, 2))
  odak <- e$pk_filter_focus(list(aggregation = "SUM", group_column = "G", focus_columns = "Tutar", order = " DESC "), veri)
  expect_identical(odak$order, "desc")
})

test_that("odaksız toplamda tek ölçü sıralanır, birden çok ölçüde belirsizlik açıklanır", {
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "B"), Tutar = c(1, 2), Saat = c(9, 3))
  talimat <- list(aggregation = "sum", group_column = "G", order = "desc")
  s <- .ozet_calistir(e, veri[1:2], talimat, list(Tutar = .olcu()))
  expect_identical(s$ozet$G, c("B", "A"))
  s <- .ozet_calistir(e, veri, talimat, list(Tutar = .olcu(), Saat = .olcu()))
  expect_true(s$karar$focus$unsorted)
  expect_match(paste(s$karar$disclosures, collapse = " "), "istenen sütuna göre sıralanamadı")
})

test_that("grup sayımında sonuçta bulunmayan sıralama sütunu açıklanır", {
  e <- .ozet_env()
  veri <- data.frame(G = c("A", "A", "B"), Tutar = c(1, 1, 9))
  s <- .ozet_calistir(e, veri, list(aggregation = "group_by", group_column = "G", focus_columns = "Tutar",
                                    order = "desc"), list(Tutar = .olcu()))
  expect_true(s$karar$focus$unsorted)
  expect_match(paste(s$karar$disclosures, collapse = " "), "istenen sütuna göre sıralanamadı")
})

test_that("64 bit ve tarih-saat gruplarında payda her grubun kendi satırlarıdır", {
  skip_if_not_installed("bit64")
  e <- .ozet_env()
  # Sıfır ile eksik 64 bit değer ve POSIXlt anahtarı ayrı eşleştirmede karışıyordu.
  anahtarlar <- list(
    bit64::as.integer64(c("0", NA, NA)),
    bit64::as.integer64(c("9007199254740992", "9007199254740993", "9007199254740993")),
    as.POSIXlt(as.POSIXct("2025-01-01 10:00:00", tz = "UTC") + c(0, 1, 1))
  )
  for (anahtar in anahtarlar) {
    veri <- data.frame(Tutar = c(1, 2, NA))
    veri$G <- anahtar
    ozet <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "G", focus_columns = "Tutar"),
                           list(Tutar = .olcu()))$ozet
    expect_equal(nrow(ozet), 2L)
    expect_equal(attr(ozet, "pk_rows"), c(1L, 2L))
    expect_equal(attr(ozet, "pk_finite")$Tutar, c(1L, 1L))
  }
})

test_that("kırılım sütunu aynı anda ölçü olarak toplanmaz", {
  e <- .ozet_env()
  veri <- data.frame(Yil = c(2024, 2024, 2025), Tutar = c(1, 2, 3))
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Yil"), list(Yil = .olcu(), Tutar = .olcu()))
  expect_length(s$karar$aggregation_error, 0L)
  expect_equal(s$ozet$Yil, c(2024, 2025))
  expect_equal(s$ozet$Tutar, c(3, 3))
})

test_that("kod sütunu metin sırasını, saatli gün başı yazımı takvim sırasını kullanır", {
  e <- .ozet_env()
  kod <- c("10.20.3000", "01.99.0001", "05.45.0002")
  sira <- function(x) e$.pk_sira_indeksi(e$.pk_sira_anahtari(x), FALSE)
  expect_identical(sira(kod), c(2L, 3L, 1L))
  expect_identical(sira(c("02.01.2025 08:00", "01.02.2025 07:00", "02.01.2025 07:30")), c(3L, 1L, 2L))
})

test_that("toplam ve listede gruplar istenirse kayıt sayısına göre sıralanır", {
  e <- .ozet_env()
  veri <- data.frame(Ekip = rep(c("A", "B", "C"), c(1, 3, 2)), Tutar = c(100, 1, 1, 1, 5, 5))
  iste <- function(tur, yon) .ozet_calistir(e, veri, list(aggregation = tur, group_column = "Ekip",
    focus_columns = "Tutar", order = yon, order_by_count = TRUE), list(Tutar = .olcu()))
  adlar <- function(s) vapply(s$paket$groups$top, function(g) as.character(g$group)[1], "")
  for (tur in c("sum", "list")) {
    expect_match(paste(adlar(iste(tur, "desc")), collapse = " "), "B.*C.*A")
    expect_match(paste(adlar(iste(tur, "asc")), collapse = " "), "A.*C.*B")
  }
  expect_identical(iste("sum", "desc")$ozet$Ekip, c("B", "C", "A"))
  # Ayrı istek yoksa sıra ölçüden gelir.
  s <- .ozet_calistir(e, veri, list(aggregation = "sum", group_column = "Ekip", focus_columns = "Tutar", order = "desc"), list(Tutar = .olcu()))
  expect_identical(s$ozet$Ekip[1], "A")
})

test_that("sayım özetinde ad sütunu sıralamayı belirsiz kılmaz, toplanamayan ölçü uyarır", {
  e <- .ozet_env()
  veri <- data.frame(Ekip = c("A", "B", "B"), Sorumlu = c("x", "y", "z"), Tutar = 1:3)
  say <- function(sutun) .ozet_calistir(e, veri, list(aggregation = "group_by", group_column = "Ekip", focus_columns = sutun, order = "desc"),
                                        list(Tutar = .olcu(), Sorumlu = list(role = "dimension")))
  expect_identical(say("Sorumlu")$karar$focus$order, "desc")
  expect_length(say("Tutar")$karar$focus$order, 0L)
  # Kayıtlar korunurken yapılamayan toplam hata değil uyarıdır.
  s <- .ozet_calistir(e, data.frame(Ekip = c("A", "B"), Oran = c(1, 2)), list(aggregation = "sum", focus_columns = "Oran"),
                      list(Oran = .olcu(additive = FALSE)))
  expect_length(s$karar$aggregation_error, 0L)
  expect_match(s$karar$sum_warning, "uygulanamadı", fixed = TRUE)
})

test_that("gün sayısı, boşluklu tarih ve yer tutucu hücre doğru okunur", {
  e <- .ozet_env()
  expect_identical(format(e$.pk_as_date_safe(c(19723, 2024, 45000.5, NA))), c("2024-01-01", NA, NA, NA))
  expect_null(e$.pk_as_date_safe(c(2024, 2025)))
  expect_identical(format(e$.pk_as_date_safe(c(" 2024-01-05 ", "2024-01-06"))), c("2024-01-05", "2024-01-06"))
  expect_identical(e$.pk_saat_eki(" 2024-01-05 10:30 "), "10:30")
  expect_identical(e$.pk_sira_indeksi(e$.pk_sira_anahtari(c("05.02.2024", "-", "31.01.2024", "01.03.2024")), FALSE), c(3L, 1L, 4L, 2L))
  # Öne çıkan kayıtta sayısal gün de tarih olarak görünür.
  p <- .ozet_calistir(e, data.frame(Ad = c("A", "B"), Gun = c(19723, 19754)), list(focus_columns = c("Gun", "Ad"), order = "desc"),
                      list(Gun = list(role = "date")))$paket
  expect_match(e$pk_packet_render(p)$text, "2024-02-01", fixed = TRUE)
  expect_false(grepl("19754", e$pk_compose_facts_summary(p$facts, packet = p), fixed = TRUE))
})

test_that("eşitlik sayısının yuvası yanıtta çözülür ve doğrulanır", {
  e <- .ozet_env()
  p <- .ozet_calistir(e, data.frame(Ad = c("P1", "P2", "P3"), Saat = c(9, 9, 1)), list(focus_columns = c("Saat", "Ad"), order = "desc"),
                      list(Saat = .olcu()))$paket
  olgu <- Filter(function(f) identical(f$aggregation, "tie_count"), p$highlights$ties$facts)[[1]]
  yuva <- e$pk_fact_reference_token(olgu$fact_id)
  expect_match(e$pk_packet_render(p)$text, yuva, fixed = TRUE)
  sonuc <- e$pk_numeric_provenance_validate(paste("En yüksek değeri", yuva, "kayıt paylaşıyor."),
                                            c(p$facts, p$highlights$facts, p$highlights$ties$facts))
  expect_match(sonuc$kept, "En yüksek değeri 2 kayıt paylaşıyor", fixed = TRUE)
  # Grup eşitliği de pakette basılan yuvayla anlatılır ve basılan her yuva çözülür.
  p <- .ozet_calistir(e, data.frame(Ekip = c("A", "B", "C"), Tutar = c(5, 5, 2)),
                      list(aggregation = "sum", group_column = "Ekip", focus_columns = "Tutar", order = "desc"), list(Tutar = .olcu()))$paket
  metin <- e$pk_packet_render(p)$text
  satir <- grep("İlk sırayı paylaşan grup", strsplit(metin, "\n", fixed = TRUE)[[1]], fixed = TRUE, value = TRUE)
  expect_length(satir, 1L)
  olgular <- e$pk_packet_all_facts(p)
  yuva <- substr(satir, regexpr("{{", satir, fixed = TRUE), regexpr("}}", satir, fixed = TRUE) + 1L)
  sonuc <- e$pk_numeric_provenance_validate(paste("İlk sırayı", yuva, "ekip paylaşıyor."), olgular)
  expect_identical(sonuc$kept, "İlk sırayı 2 ekip paylaşıyor.")
  for (parca in strsplit(metin, "{{fact:", fixed = TRUE)[[1]][-1]) {
    jeton <- paste0("{{fact:", strsplit(parca, "}}", fixed = TRUE)[[1]][1], "}}")
    expect_false(grepl("değer yok", e$pk_numeric_provenance_validate(jeton, olgular)$kept, fixed = TRUE), info = jeton)
  }
})
