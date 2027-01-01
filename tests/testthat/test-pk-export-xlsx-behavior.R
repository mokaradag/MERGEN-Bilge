# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-export-xlsx-behavior.R
# Açıklama: Faz 2 — Excel/CSV dışa aktarımı (§5.9) ve yanıt kompozisyonu (§5.8).
#
#           Kanıtlanan sözleşmeler:
#             * yerel tipler korunur (sayısal sayısal, Türkçe metin bozulmadan),
#             * yazıcıya özgü yüzde sözleşmesi — `writexl` tabanı 61,3'ü
#               `Tamamlanma (%)` başlığı altında SAYISAL saklar; hiçbir yol
#               %6130,0 üretemez,
#             * `Bilgi` sayfasında RLS ÖNCESİ satır sayısı BULUNMAZ,
#               `bilge_yolac_downloads` KULLANILMAZ,
#             * parça tavanı aşılırsa AÇIK RET; sessiz kırpma YOK,
#             * doğrulama başarısızsa CSV yedeği; karakter formül benzeri
#               değerler etkisizleştirilir ama sayısal -125,50 SAYI kalır,
#             * meşru mükerrer satırlar korunur.
#
#           `readxl` yalnızca SAKLANAN DEĞERİ kanıtlar, render edilen stili
#           değil. Gerçek Excel görünümü VM kapısıdır.
#
#           Tümü ÇEVRİMDIŞI: gerçek DB, LLM, tarayıcı, SSO, ağ veya gerçek sır
#           KULLANILMAZ; fixture'lar sentetiktir.
# ==============================================================================

.pk_export_env <- function() {
  repo_root <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  env$safe_unlink_if_exists <- function(path) {
    if (!is.null(path) && is.character(path) && length(path) == 1L &&
        !is.na(path) && nzchar(path) && file.exists(path)) {
      try(unlink(path, force = TRUE), silent = TRUE)
    }
    invisible(TRUE)
  }

  for (dosya in c("helpers_pk_config.R", "helpers_pk_text_turkish.R",
                  "helpers_pk_fact_reference.R", "helpers_pk_fact_reference_scan.R",
                  "helpers_pk_precision.R", "helpers_pk_packet_stats.R", "helpers_pk_packet_context_facts.R", "helpers_pk_packet_keys.R", "helpers_pk_analysis_packet.R",
                  "helpers_pk_packet_render.R", "helpers_pk_export_plan.R",
                  "helpers_pk_export_csv.R", "helpers_pk_export_workbook.R",
                  "helpers_pk_export_xlsx.R",
                  "helpers_pk_export_serve.R",
                  "helpers_pk_answer_compose.R", "helpers_pk_answer_facts_summary.R")) {
    source(file.path(repo_root, "R", dosya), encoding = "UTF-8", local = env)
  }
  env
}

.pk_export_code_only <- function(rel_path) {
  full <- file.path(resolve_repo_root_for_tests(), rel_path)
  size <- suppressWarnings(file.info(full)$size[1])
  if (is.na(size) || size <= 0) {
    # BOŞ DOSYA DA VACUOUS GEÇİRİR: bu dosyalardaki taramaların çoğu
    # `expect_false(grepl(...))` biçimindedir ve boş dize hepsini karşılar.
    stop(sprintf("Kaynak dosya BOŞ ya da okunamıyor: %s", full), call. = FALSE)
  }
  con <- file(full, open = "rb")
  on.exit(close(con), add = TRUE)
  raw_data <- readBin(con, what = "raw", n = size)
  txt <- suppressWarnings(iconv(list(raw_data), from = "UTF-8", to = "UTF-8", sub = "byte")[[1]])
  # COZULEMEYEN KAYNAK DURDURUR (PR #705 inceleme, P2): `return("")` hemen
  # yukaridaki BOS DOSYA korumasini etkisiz kiliyordu; bos dize bu dosyadaki
  # olumsuz taramalarin (`expect_false(grepl(...))`) hepsini karsilar ve
  # sozlesme HICBIR kaynak metni taranmadan "gecti" raporlar.
  if (is.na(txt)) {
    stop(sprintf("Kaynak dosya UTF-8 olarak cozulemedi: %s", full), call. = FALSE)
  }
  satirlar <- strsplit(enc2utf8(txt), "\n", fixed = TRUE)[[1]]
  satirlar <- satirlar[!grepl("^\\s*#", satirlar, perl = TRUE, useBytes = TRUE)]
  paste(satirlar, collapse = "\n")
}

.pk_export_query <- function() {
  list(id = "q_sentetik", name = "Sentetik Sorgu", meta = list(column_meta = list(
    TamamlanmaYuzde = list(label = "Tamamlanma", role = "measure", unit = "%",
                           decimals = 1L, percent_scale = "points", additive = FALSE),
    Tutar = list(label = "Tutar", role = "measure", unit = "TL", decimals = 2L,
                 additive = TRUE),
    ProjeAdi = list(label = "Proje Adı", role = "dimension")
  )))
}

.pk_export_data <- function(n = 20L) {
  data.frame(
    ProjeAdi = rep(c("SENTETIK ÇALIŞMA İSTANBUL", "SENTETIK ÖLÇÜM"), length.out = n),
    TamamlanmaYuzde = rep(c(61.3, 20.0), length.out = n),
    Tutar = rep(c(-125.50, 1000.25), length.out = n),
    Not = rep(c("-KAPALI-", "=1+1", "normal metin", "@kullanici", "duz"),
              length.out = n),
    stringsAsFactors = FALSE
  )
}

.pk_export_dir <- function() {
  yol <- file.path(tempdir(), paste0("pk_export_test_", as.integer(runif(1, 1, 1e9))))
  dir.create(yol, recursive = TRUE, showWarnings = FALSE)
  yol
}

# --- Parca plani ve ACIK RET --------------------------------------------------

test_that("Sinirin altindaki sonuc tek parcada aktarilir", {
  env <- .pk_export_env()
  plan <- env$pk_export_plan(data.frame(A = seq_len(500)), max_rows = 1000L)

  expect_identical(plan$status, "ok")
  expect_length(plan$parts, 1L)
  expect_identical(plan$parts[[1]]$sheet, "Veri")
  expect_equal(plan$total_rows, 500L)
})

test_that("Sinirin ustundeki sonuc DOGRULANABILIR numarali parcalara bolunur", {
  env <- .pk_export_env()
  # `max_parts` DE SABITLENIR: varsayilan `MERGEN_PK_EXPORT_MAX_PARTS` degerinden
  # cozulur, dolayisiyla kosucuda kucuk bir deger tanimliysa plan `ok` yerine
  # parca-tavani reddine duser ve test URETIM DOGRUYKEN basarisiz olurdu.
  plan <- env$pk_export_plan(data.frame(A = seq_len(2500)), max_rows = 1000L,
                             max_parts = 50L)

  expect_identical(plan$status, "ok")
  expect_length(plan$parts, 3L)
  expect_identical(vapply(plan$parts, function(p) p$sheet, character(1)),
                   c("Veri_001", "Veri_002", "Veri_003"))
  # Her satir TAM OLARAK bir kez gorunur.
  hepsi <- unlist(lapply(plan$parts, function(p) p$ordinals))
  expect_identical(sort(hepsi), seq_len(2500L))
  expect_equal(anyDuplicated(hepsi), 0L)
})

test_that("Parca tavani asilirsa dosya SESSIZCE KIRPILMAZ; ACIKCA reddedilir", {
  env <- .pk_export_env()
  plan <- env$pk_export_plan(data.frame(A = seq_len(10000)), max_rows = 1000L,
                             max_parts = 3L)

  expect_identical(plan$status, "refuse")
  expect_length(plan$parts, 0L)
  expect_match(plan$message, "Sonuç 10.000 kayıt içeriyor", fixed = TRUE)
  expect_match(plan$message, "(3.000 kayıt)", fixed = TRUE)
  expect_match(plan$message, "tarih aralığı ya da proje", fixed = TRUE)
})

test_that("Sayfa adi Excel kurallarina indirgenir; Turkce karakter KORUNUR", {
  env <- .pk_export_env()
  expect_identical(env$pk_export_sheet_name("Proje/Kaynak: Özet*"), "Proje Kaynak Özet")
  expect_true(nchar(env$pk_export_sheet_name(strrep("a", 60), 2L)) <= 31L)
  expect_identical(env$pk_export_sheet_name("Veri", 7L), "Veri_007")
})

# --- Yuzde sozlesmesi (YAZICIYA OZGU) -----------------------------------------

test_that("düz yazım: yüzde-puan SAYISAL saklanir, baslik '(%)' tasir", {
  env <- .pk_export_env()
  hazir <- env$pk_export_prepare_percent(.pk_export_data(4L),
                                         .pk_export_query()$meta, formatted = FALSE)

  expect_equal(hazir$data$TamamlanmaYuzde[1], 61.3)
  expect_true("Tamamlanma (%)" %in% hazir$headers)
  expect_true("TamamlanmaYuzde" %in% hazir$percent_columns)
})

test_that("biçimli yazım: kesir saklanır ve baslikta '(%)' bulunmaz", {
  env <- .pk_export_env()
  hazir <- env$pk_export_prepare_percent(.pk_export_data(4L),
                                         .pk_export_query()$meta, formatted = TRUE)

  expect_equal(hazir$data$TamamlanmaYuzde[1], 0.613)
  expect_true("Tamamlanma" %in% hazir$headers)
  expect_false("Tamamlanma (%)" %in% hazir$headers)
})

test_that("percent_scale = fraction her iki yolda da dogru olceklenir", {
  env <- .pk_export_env()
  meta <- list(column_meta = list(
    Oran = list(label = "Oran", role = "measure", unit = "%", decimals = 1L,
                percent_scale = "fraction")
  ))
  veri <- data.frame(Oran = 0.613)

  taban <- env$pk_export_prepare_percent(veri, meta, formatted = FALSE)
  expect_equal(taban$data$Oran[1], 61.3)

  bicimli <- env$pk_export_prepare_percent(veri, meta, formatted = TRUE)
  expect_equal(bicimli$data$Oran[1], 0.613)
})

test_that("percent_scale beyan edilmemisse deger OLCEKLENMEZ ve durum ifsa edilir", {
  env <- .pk_export_env()
  meta <- list(column_meta = list(
    Oran = list(label = "Oran", role = "measure", unit = "%", decimals = 1L)
  ))

  hazir <- env$pk_export_prepare_percent(data.frame(Oran = 61.3), meta, formatted = TRUE)
  expect_equal(hazir$data$Oran[1], 61.3)
  expect_length(hazir$percent_columns, 0L)
  expect_true(any(grepl("percent_scale", hazir$notes, fixed = TRUE)))
})

test_that("Hicbir yol %6130 buyuklugunde bir deger URETEMEZ", {
  env <- .pk_export_env()
  meta <- .pk_export_query()$meta

  for (bicimli in c(FALSE, TRUE)) {
    hazir <- env$pk_export_prepare_percent(.pk_export_data(2L), meta, formatted = bicimli)
    goruntulenen <- if (bicimli) hazir$data$TamamlanmaYuzde * 100 else hazir$data$TamamlanmaYuzde
    expect_true(all(goruntulenen <= 100),
                info = sprintf("formatted=%s icin gosterilen yuzde 100'u asti.", bicimli))
  }
})

# --- Gercek dosya yazimi ve dogrulama -----------------------------------------

test_that("5.000 satirlik sonuc dogru bir XLSX uretir ve geri okunur", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")

  env <- .pk_export_env()
  veri <- .pk_export_data(5000L)
  q <- .pk_export_query()
  paket <- env$pk_packet_build(veri, q, list(authorized_rows = 5000L, filtered_rows = 5000L))

  # SATIR TAVANI SABİTLENİR: `MERGEN_PK_EXPORT_MAX_ROWS` `.Renviron` ile
  # ayarlanabilir. Dağıtım kabuğu 5000'in ALTINDA bir değer verirse dışa
  # aktarım parçalanır, tek dosya/"Veri" sayfası iddiaları üretim doğru olduğu
  # hâlde kırılır.
  testthat::skip_if_not_installed("withr")
  artefakt <- withr::with_envvar(
    # BAYT VE PARÇA TAVANLARI DA SABİTLENİR: `pk_export_build()` yalnızca satır
    # tavanında değil, BAYT tavanı aşıldığında da CSV yoluna düşer. Yapılandırılmış
    # bir VM/CI kabuğu küçük bir `MERGEN_PK_EXPORT_MAX_BYTES_MB` dışa aktarırsa
    # 5000 satırlık fikstür `csv_fallback` döner ve ÜRETİM DOĞRU olduğu hâlde
    # aşağıdaki iddia kırılırdı (satır anahtarı için ZATEN belgelenen gerekçe).
    list(MERGEN_PK_EXPORT_MAX_ROWS = NA_character_,
         MERGEN_PK_EXPORT_MAX_BYTES_MB = NA_character_,
         MERGEN_PK_EXPORT_MAX_PARTS = NA_character_),
    env$pk_export_build(
      veri, paket,
      context = list(query_id = "q_sentetik", query_name = "Sentetik Sorgu",
                     authorized_rows = 5000L, filtered_rows = 5000L),
      base_name = "sentetik", dir = .pk_export_dir(), query = q
    )
  )

  expect_identical(artefakt$status, "ok")
  expect_length(artefakt$files, 1L)
  expect_equal(artefakt$total_rows, 5000L)

  yol <- artefakt$files[[1]]$path
  expect_true(file.exists(yol))

  sayfalar <- readxl::excel_sheets(yol)
  expect_true(all(c("Veri", "Özet", "Bilgi") %in% sayfalar))

  okunan <- as.data.frame(readxl::read_excel(yol, sheet = "Veri"))
  expect_equal(nrow(okunan), 5000L)

  # inceleme bulgusu: BEYAN EDILEN BIRIM basliga tasinir; aksi halde veri
  # sayfasi "saat mi gun mu TL mi" sorusunu yanitlayamiyordu.
  expect_true("Tutar (TL)" %in% names(okunan))
  # Yerel tipler: sayisal sayisal kalir, as.character()'a cevrilmez.
  expect_true(is.numeric(okunan[["Tutar (TL)"]]))
  expect_equal(okunan[["Tutar (TL)"]][1], -125.50)
  bicimli <- env$.pk_export_formatted_available()
  yuzde_basligi <- if (bicimli) "Tamamlanma" else "Tamamlanma (%)"
  expect_true(is.numeric(okunan[[yuzde_basligi]]))
  expect_equal(okunan[[yuzde_basligi]][1], if (bicimli) 0.613 else 61.3)

  # Turkce metin bozulmadan gidip gelir.
  expect_true(any(grepl("SENTETIK ÇALIŞMA İSTANBUL", okunan[["Proje Adı"]], fixed = TRUE)))
})

test_that("Bilgi sayfasi RLS ONCESI satir sayisini ICERMEZ", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")

  env <- .pk_export_env()
  veri <- .pk_export_data(10L)
  q <- .pk_export_query()

  artefakt <- env$pk_export_build(
    veri, env$pk_packet_build(veri, q, list(authorized_rows = 120L, filtered_rows = 10L)),
    context = list(query_id = "q_sentetik", query_name = "Sentetik Sorgu",
                   authorized_rows = 120L, filtered_rows = 10L,
                   # Cagiran kazara gecirse bile Bilgi sayfasina YAZILMAZ.
                   pre_rls_rows = 41930L),
    base_name = "sentetik", dir = .pk_export_dir(), query = q
  )

  bilgi <- as.data.frame(readxl::read_excel(artefakt$files[[1]]$path, sheet = "Bilgi"))
  metin <- paste(unlist(bilgi), collapse = " ")

  expect_true(grepl("120", metin, fixed = TRUE))
  expect_false(grepl("41930", metin, fixed = TRUE))
  expect_true(any(bilgi$Alan == "Yetkiniz dâhilindeki kayıt"))
  expect_false(any(grepl("RLS oncesi", bilgi$Alan, fixed = TRUE)))
})

test_that("Cok parcali aktarimda her satir TAM OLARAK bir kez yazilir", {
  testthat::skip_if_not_installed("withr")
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")

  env <- .pk_export_env()
  veri <- data.frame(Sira = seq_len(250), Ad = paste0("SENTETIK_", seq_len(250)),
                     stringsAsFactors = FALSE)

  # `MERGEN_PK_EXPORT_MAX_PARTS` DE SABITLENIR (PR #705 incelemesi, P3):
  # yapilandirilabilir bir anahtardir ve dagitim/CI kabugu `2` verirse
  # 250/100 plani 3 parca ister, plan `refused` doner ve uretim dogru oldugu
  # halde test kirilirdi.
  #
  # `MERGEN_PK_EXPORT_MAX_BYTES_MB` AYNI GEREKCEYLE SABITLENIR (PR #705
  # inceleme): `.pk_export_plan()` bayt tavanini da uygular; yapilandirilmis
  # bir VM/CI kabugu kucuk bir deger disa aktarirsa 250 satirlik plan
  # `refused` doner ve bu test uretim DOGRUYKEN kirilirdi (satir tavani
  # sabitlemesiyle ayni sinif).
  withr::with_envvar(list(MERGEN_PK_EXPORT_MAX_ROWS = "100",
                          MERGEN_PK_EXPORT_MAX_BYTES_MB = NA_character_,
                          MERGEN_PK_EXPORT_MAX_PARTS = NA_character_), {
    artefakt <- env$pk_export_build(
      veri, list(facts = list()),
      context = list(query_id = "q_sentetik", authorized_rows = 250L, filtered_rows = 250L),
      base_name = "sentetik", dir = .pk_export_dir()
    )

    expect_identical(artefakt$status, "ok")
    yol <- artefakt$files[[1]]$path
    sayfalar <- readxl::excel_sheets(yol)
    expect_true(all(c("Veri_001", "Veri_002", "Veri_003") %in% sayfalar))

    hepsi <- do.call(rbind, lapply(c("Veri_001", "Veri_002", "Veri_003"), function(s) {
      as.data.frame(readxl::read_excel(yol, sheet = s))
    }))
    expect_equal(nrow(hepsi), 250L)
    expect_equal(sort(hepsi$Sira), seq_len(250L))
  })
})

test_that("Parca tavani asilirsa dosya URETILMEZ ve ret mesaji doner", {
  testthat::skip_if_not_installed("withr")
  env <- .pk_export_env()
  withr::with_envvar(list(MERGEN_PK_EXPORT_MAX_ROWS = "10",
                          MERGEN_PK_EXPORT_MAX_PARTS = "2"), {
    artefakt <- env$pk_export_build(
      data.frame(A = seq_len(100)), list(facts = list()), list(),
      base_name = "sentetik", dir = .pk_export_dir()
    )

    expect_identical(artefakt$status, "refused")
    expect_length(artefakt$files, 0L)
    expect_match(artefakt$message, "dosya sınırını", fixed = TRUE)
  })
})

test_that("MESRU MUKERRER satirlar korunur; tekillestirme YAPILMAZ", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")

  env <- .pk_export_env()
  veri <- data.frame(Ad = rep("AYNI SATIR", 8L), Deger = rep(5, 8L),
                     stringsAsFactors = FALSE)

  artefakt <- env$pk_export_build(veri, list(facts = list()), list(),
                                  base_name = "sentetik", dir = .pk_export_dir())

  expect_identical(artefakt$status, "ok")
  okunan <- as.data.frame(readxl::read_excel(artefakt$files[[1]]$path, sheet = "Veri"))
  expect_equal(nrow(okunan), 8L)
})

test_that("Coklu-kume dogrulamasi mukerrerleri korur ama eksik satiri YAKALAR", {
  env <- .pk_export_env()
  kaynak <- data.frame(A = c("x", "x", "y"), B = c(1, 1, 2), stringsAsFactors = FALSE)

  expect_true(env$pk_export_verify_multiset(kaynak, kaynak)$ok)

  eksik <- kaynak[1:2, , drop = FALSE]
  expect_false(env$pk_export_verify_multiset(kaynak, eksik)$ok)

  # Ayni satir sayisi ama farkli icerik: yakalanmalidir.
  bozuk <- kaynak
  bozuk$B[3] <- 999
  expect_false(env$pk_export_verify_multiset(kaynak, bozuk)$ok)

  # Mukerrer satirlarin BIRI kaybolup baskasi eklenirse de yakalanir.
  degistirilmis <- data.frame(A = c("x", "y", "y"), B = c(1, 2, 2),
                              stringsAsFactors = FALSE)
  expect_false(env$pk_export_verify_multiset(kaynak, degistirilmis)$ok)
})

# --- CSV yedegi ve formul etkisizlestirme -------------------------------------

test_that("CSV yedeginde KARAKTER formul benzeri degerler etkisizlestirilir", {
  env <- .pk_export_env()
  veri <- data.frame(
    Not = c("-KAPALI-", "=1+1", "+ek", "@kullanici", "normal metin", "Türkçe ölçüm"),
    Tutar = c(-125.50, 1000, -1, 2, 3, 4),
    stringsAsFactors = FALSE
  )

  temiz <- env$pk_export_neutralize_csv(veri)

  expect_identical(temiz$Not[1], "'-KAPALI-")
  expect_identical(temiz$Not[2], "'=1+1")
  expect_identical(temiz$Not[3], "'+ek")
  expect_identical(temiz$Not[4], "'@kullanici")
  # Sıradan Türkçe metne DOKUNULMAZ.
  expect_identical(temiz$Not[5], "normal metin")
  expect_identical(temiz$Not[6], "Türkçe ölçüm")

  # MESRU SAYISAL negatif tutar SAYI kalir.
  expect_true(is.numeric(temiz$Tutar))
  expect_equal(temiz$Tutar[1], -125.50)
})

test_that("Dogrulama basarisiz olursa XLSX SUNULMAZ; BOM'lu CSV yedegine dusulur", {
  skip_if_not_installed("writexl")

  env <- .pk_export_env()
  # Dogrulamayi bilerek basarisiz kilariz: gercek yazim yolu degismez.
  env$pk_export_verify_file <- function(path, plan, sheets) {
    list(ok = FALSE, reason = "sentetik dogrulama hatasi")
  }

  veri <- data.frame(Not = c("=1+1", "duz"), Tutar = c(-125.50, 5),
                     stringsAsFactors = FALSE)
  artefakt <- env$pk_export_build(veri, list(facts = list()), list(),
                                  base_name = "sentetik", dir = .pk_export_dir())

  expect_identical(artefakt$status, "csv_fallback")
  # inceleme bulgusu: yedek yalnizca ham veri parcasini degil, XLSX'teki
  # `Ozet`/`Bilgi` denetim baglamini da yan dosya olarak yazar; aksi halde
  # indirilen/paylasilan CSV hangi populasyonu ve filtreleri temsil ettigini
  # kaybediyordu.
  expect_length(artefakt$files, 3L)
  expect_true(any(grepl("_Ozet_", vapply(artefakt$files, function(f) f$name, character(1)),
                        fixed = TRUE)))
  expect_true(any(grepl("_Bilgi_", vapply(artefakt$files, function(f) f$name, character(1)),
                        fixed = TRUE)))
  expect_identical(artefakt$files[[1]]$format, "csv")
  expect_true(grepl("CSV", artefakt$message, fixed = TRUE))

  yol <- artefakt$files[[1]]$path
  expect_true(file.exists(yol))
  # Dogrulanmayan XLSX diskte BIRAKILMAZ.
  expect_length(list.files(dirname(yol), pattern = "\\.xlsx$"), 0L)

  bayt <- readBin(yol, "raw", 3L)
  expect_identical(bayt, as.raw(c(0xEF, 0xBB, 0xBF)))

  icerik <- paste(readLines(yol, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_true(grepl("'=1+1", icerik, fixed = TRUE))
  expect_true(grepl("-125.5", icerik, fixed = TRUE))
})

# --- Guvenlik: global indirme dizini KULLANILMAZ ------------------------------

test_that("Disa aktarim bilge_yolac_downloads altina YAZMAZ", {
  for (dosya in c("R/helpers_pk_export_xlsx.R", "R/helpers_pk_export_serve.R",
                  "R/helpers_pk_export_plan.R",
                  "R/helpers_pk_analysis_result.R")) {
    kod <- .pk_export_code_only(dosya)
    expect_false(grepl("bilge_yolac_downloads", kod, fixed = TRUE, useBytes = TRUE),
                 info = sprintf("%s global indirme dizinini kullanmamalidir.", dosya))
    expect_false(grepl("addResourcePath", kod, fixed = TRUE, useBytes = TRUE),
                 info = sprintf("%s global kaynak yolu kaydetmemelidir.", dosya))
  }

  # Sunma/temizleme katmani AYRI dosyadadir (helpers_pk_export_serve.R); uretim
  # katmani Shiny oturumuna DOKUNMAZ.
  kod <- .pk_export_code_only("R/helpers_pk_export_serve.R")
  expect_true(grepl("registerDataObj", kod, fixed = TRUE, useBytes = TRUE))
  # inceleme bulgusu: `register_session_cleanup_on_end()` oturum basina
  # YALNIZCA BIR KEZ kayit kabul eder ve sonraki extra_cleanup listelerini
  # eklemez; disa aktarim temizligi bu yuzden hic calismayabiliyordu. Yollar
  # artik oturum defterine yazilir ve defteri bosaltan TEK bir geri cagri
  # kaydedilir.
  expect_true(grepl("onSessionEnded", kod, fixed = TRUE, useBytes = TRUE))
  expect_true(grepl("pk_export_cleanup_paths", kod, fixed = TRUE, useBytes = TRUE))
  # Indirme dosyayi BELLEGE ALMADAN akitir.
  expect_true(grepl("list(file = data$path", kod, fixed = TRUE, useBytes = TRUE))
})

test_that("Sunum oturum kapsamlidir ve oturum bitiminde temizlik kaydedilir", {
  skip_if_not_installed("writexl")

  env <- .pk_export_env()
  kayitli <- new.env(parent = emptyenv())
  kayitli$geri_cagrilar <- list()

  sahte_session <- list(
    registerDataObj = function(name, data, filterFunc) paste0("session/", name),
    onSessionEnded = function(fn) {
      kayitli$geri_cagrilar[[length(kayitli$geri_cagrilar) + 1L]] <- fn
      invisible(TRUE)
    },
    userData = new.env(parent = emptyenv())
  )

  artefakt <- env$pk_export_build(data.frame(A = 1:3), list(facts = list()), list(),
                                  base_name = "sentetik", dir = .pk_export_dir())
  sunulan <- env$pk_export_serve(sahte_session, artefakt)
  yol <- sunulan$files[[1]]$path

  expect_true(grepl("^session/pk_export_", sunulan$files[[1]]$url))
  expect_length(kayitli$geri_cagrilar, 1L)
  expect_true(yol %in% sahte_session$userData$pk_export_cleanup_paths)
  expect_true(file.exists(yol))

  # Ikinci bir disa aktarim, geri cagriyi TEKRAR kaydetmez ama defteri buyutur.
  ikinci <- env$pk_export_serve(
    sahte_session,
    env$pk_export_build(data.frame(A = 4:6), list(facts = list()), list(),
                        base_name = "sentetik2", dir = .pk_export_dir())
  )
  expect_length(kayitli$geri_cagrilar, 1L)
  expect_true(ikinci$files[[1]]$path %in% sahte_session$userData$pk_export_cleanup_paths)

  # Oturum bitince HER IKI dosya da silinir.
  kayitli$geri_cagrilar[[1]]()
  expect_false(file.exists(yol))
  expect_false(file.exists(ikinci$files[[1]]$path))
})

test_that("Her disa aktarim TEKIL bir calisma dizinine yazar (cakisma yok)", {
  skip_if_not_installed("writexl")

  env <- .pk_export_env()
  kok <- .pk_export_dir()
  veri <- data.frame(A = 1:3)

  a <- env$pk_export_build(veri, list(facts = list()), list(),
                           base_name = "ayni_ad", dir = kok)
  b <- env$pk_export_build(veri, list(facts = list()), list(),
                           base_name = "ayni_ad", dir = kok)

  expect_false(identical(a$files[[1]]$path, b$files[[1]]$path))
  expect_true(file.exists(a$files[[1]]$path))
  expect_true(file.exists(b$files[[1]]$path))
})

.pk_export_pin_thresholds <- function(code) {
  # EŞİK VARSAYILANLARI SABİTLENİR: bu anahtarlar `.Renviron` ile
  # yapılandırılabilir; dağıtım kabuğunda tanımlıysa üretim çözümleyicisi doğru
  # olduğu hâlde varsayılan iddiaları kırılırdı (satır 278/301'deki
  # `MERGEN_PK_EXPORT_MAX_ROWS` sabitlemesiyle aynı gerekçe).
  withr::with_envvar(
    list(
      MERGEN_PK_PREVIEW_ROWS       = NA_character_,
      MERGEN_PK_DT_MAX_ROWS        = NA_character_,
      MERGEN_PK_INLINE_MAX_ROWS    = NA_character_,
      MERGEN_PK_INLINE_MAX_COLS    = NA_character_,
      MERGEN_PK_INLINE_MAX_COLS_DT = NA_character_
    ),
    code
  )
}

# --- Yanit kompozisyonu (§5.8) ------------------------------------------------

test_that("Esik kurallari SIRALIDIR ve ilk eslesen kazanir", {
  skip_if_not_installed("withr")
  env <- .pk_export_env()

  .pk_export_pin_thresholds({
    # Kural 1: kullanici acikca liste/excel istiyor.
    expect_identical(env$pk_compose_decide(3L, 3L, "listeyi ver")$mode, "attachment")
    expect_identical(env$pk_compose_decide(3L, 3L, "excel olarak ver")$rule, 1L)

    # Kural 2: 100 satir x 20 sutun HEM "<= 200 satir" HEM "> 12 sutun" saglar;
    # sira olmadan iki uygulama farkli davranirdi.
    karar <- env$pk_compose_decide(100L, 20L, "durum nedir")
    expect_identical(karar$mode, "attachment")
    expect_identical(karar$rule, 2L)

    # Kural 3: kucuk sonuc satir ici tablo.
    expect_identical(env$pk_compose_decide(10L, 5L, "durum nedir")$mode, "inline_table")

    # Kural 4: aradaki her sey.
    expect_identical(env$pk_compose_decide(100L, 10L, "durum nedir")$mode, "dt")
  })
})

test_that("Turkce liste/dokum ifadeleri yerelden bagimsiz yakalanir", {
  env <- .pk_export_env()
  for (soru in c("LİSTEYİ VER", "döküm çıkar", "Excel olarak indir",
                 "dışa aktar lütfen", "rapor hazırla")) {
    expect_true(env$pk_compose_wants_export(soru),
                info = sprintf("'%s' disa aktarim istegi sayilmali.", soru))
  }
  expect_false(env$pk_compose_wants_export("hangi projeler gecikti"))
})

test_that("dt bos sonuc var olmayan onizlemeye atif yapmaz", {
  env <- .pk_export_env()
  bos <- .pk_export_data(0L)
  karar <- list(mode = "dt", preview_rows = 10L)

  blok <- env$pk_compose_block(
    karar, bos, artifact = NULL, meta = .pk_export_query()$meta
  )

  # Boş sonuçta tablo ve teknik görünüm notu yazılmaz.
  expect_identical(blok, "")
})

test_that("Baloncuk TABLO DUVARI degildir: buyuk sonuc onizleme + ek olur", {
  skip_if_not_installed("withr")
  env <- .pk_export_env()
  veri <- .pk_export_data(400L)

  .pk_export_pin_thresholds({
    karar <- env$pk_compose_decide(400L, 4L, "durum nedir")
    blok <- env$pk_compose_block(karar, veri, artifact = NULL,
                                 meta = .pk_export_query()$meta)

    expect_identical(karar$mode, "attachment")
    satir_sayisi <- length(strsplit(blok, "\n", fixed = TRUE)[[1]])
    expect_true(satir_sayisi < 30L)
    expect_true(grepl("Önizleme", blok, fixed = TRUE))
    expect_true(grepl("400 kaydın ilk 10 kaydı", blok, fixed = TRUE))
  })
})

test_that("Markdown tablo R tarafindan uretilir ve yapiyi bozan hucreler kacisir", {
  env <- .pk_export_env()
  veri <- data.frame(
    Ad = c("a | b", "satir\nsonu"),
    Deger = c(1234.5, 2),
    stringsAsFactors = FALSE
  )

  tablo <- env$pk_compose_markdown_table(veri, max_rows = 10L, max_cols = 8L)
  expect_true(grepl("| Ad | Deger |", tablo, fixed = TRUE))
  expect_true(grepl("a \\| b", tablo, fixed = TRUE))
  expect_false(grepl("satir\nsonu", tablo, fixed = TRUE))
  expect_true(grepl("1.234,5", tablo, fixed = TRUE))
})

test_that("Ek karti dosya adi, satir x sutun ve oturum kapsamli baglanti gosterir", {
  env <- .pk_export_env()
  kart <- env$pk_compose_attachment_card(list(
    status = "ok",
    files = list(list(path = tempfile(), name = "sentetik.xlsx", rows = 312L,
                      cols = 14L, url = "session/pk_export_sentetik"))
  ))

  expect_true(grepl("sentetik.xlsx", kart, fixed = TRUE))
  expect_true(grepl("312 kayıt, 14 sütun", kart, fixed = TRUE))
  expect_true(grepl("session/pk_export_sentetik", kart, fixed = TRUE))
})

test_that("Reddedilen disa aktarim kullaniciya ACIKCA soylenir", {
  env <- .pk_export_env()
  kart <- env$pk_compose_attachment_card(list(
    status = "refused", files = list(),
    message = "Sonuç kümesi çok büyük; lütfen sorunuzu daraltın."
  ))

  expect_true(grepl("Dosya hazırlanmadı", kart, fixed = TRUE))
  expect_true(grepl("daraltın", kart, fixed = TRUE))
})

test_that("Olgu ozeti block kipi icin deterministik metin uretir", {
  env <- .pk_export_env()
  olgular <- env$pk_measure_facts(c(1, 2, 3), "Saat",
                                  list(label = "Saat", unit = "saat", decimals = 1L),
                                  additive = TRUE)
  ozet <- env$pk_compose_facts_summary(olgular)

  expect_true(grepl("Hesaplanan değerler", ozet, fixed = TRUE))
  expect_true(grepl("6,0 saat", ozet, fixed = TRUE))
  expect_false(grepl("KULLANILAMAZ", ozet, fixed = TRUE))
  expect_false(grepl("Özet sayfası", env$pk_compose_facts_summary(olgular, limit = 1L), fixed = TRUE))
  expect_match(env$pk_compose_facts_summary(olgular, limit = 1L, attachment_available = TRUE), "Özet sayfası")
})

test_that("Latin1 sutunda saklanmis Turkce metnin y/s/g harfleri disa aktarimda onarilir", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")

  env <- .pk_export_env()
  # "kırılımlarının açılmış değerlendirilmeli" -> CP1254 baytlarının Latin-1 okuması.
  bozuk <- intToUtf8(c(0x6B, 0xFD, 0x72, 0xFD, 0x6C, 0xFD, 0x6D, 0x20, 0x61, 0xE7, 0xFD,
                       0x6C, 0x6D, 0xFD, 0xFE, 0x20, 0x64, 0x65, 0xF0, 0x65, 0x72))
  dogru <- intToUtf8(c(0x6B, 0x131, 0x72, 0x131, 0x6C, 0x131, 0x6D, 0x20, 0x61, 0xE7, 0x131,
                       0x6C, 0x6D, 0x131, 0x15F, 0x20, 0x64, 0x65, 0x11F, 0x65, 0x72))
  # İzlandaca sütun ("Thordur", "Reykjavík") Latin-1 kökenli sayılmaz, olduğu gibi kalır.
  izlanda <- c(intToUtf8(c(0xDE, 0xF3, 0x72, 0xF0, 0x75, 0x72)),
               intToUtf8(c(0x52, 0x65, 0x79, 0x6B, 0x6A, 0x61, 0x76, 0xED, 0x6B)))
  veri <- data.frame(Aciklama = c(bozuk, "Toplam"), Ad = izlanda, Deger = c(1, 2),
                     stringsAsFactors = FALSE)
  # Başlık da Latin1 görüntüsüyle gelmiş olabilir: "Açıklama Türü".
  bozuk_baslik <- intToUtf8(c(0x41, 0xE7, 0xFD, 0x6B, 0x6C, 0x61, 0x6D, 0x61, 0x20, 0x54, 0xFC, 0x72, 0xFC))
  dogru_baslik <- intToUtf8(c(0x41, 0xE7, 0x131, 0x6B, 0x6C, 0x61, 0x6D, 0x61, 0x20, 0x54, 0xFC, 0x72, 0xFC))
  veri[[bozuk_baslik]] <- c("a", "b")

  # Eşikler sabitlenir: devralınan MERGEN_PK_EXPORT_* değerleri tek "Veri"
  # sayfası yerine numaralı sayfalar üretirdi.
  testthat::skip_if_not_installed("withr")
  artefakt <- withr::with_envvar(
    list(MERGEN_PK_EXPORT_MAX_ROWS = NA_character_,
         MERGEN_PK_EXPORT_MAX_BYTES_MB = NA_character_,
         MERGEN_PK_EXPORT_MAX_PARTS = NA_character_,
         MERGEN_PK_EXPORT_MAX_CELLS = NA_character_),
    env$pk_export_build(veri, list(facts = list()), list(),
                        base_name = "sentetik", dir = .pk_export_dir())
  )

  expect_identical(artefakt$status, "ok")
  okunan <- as.data.frame(readxl::read_excel(artefakt$files[[1]]$path, sheet = "Veri"))
  expect_identical(okunan$Aciklama, c(dogru, "Toplam"))
  expect_identical(okunan$Ad, izlanda)
  expect_true(dogru_baslik %in% names(okunan))
  expect_false(bozuk_baslik %in% names(okunan))
})

test_that("CSV satırları write.csv biçimini korur ve kod sayfası dışı harfi UTF-8 yazar", {
  env <- .pk_export_env()
  u <- function(...) intToUtf8(c(...))
  satir <- function(df, yerel) env$.pk_csv_lines_utf8(env$.pk_csv_prepare(df), utf8_yerel = yerel)
  ascii <- data.frame(a = c("x", NA, "q\"z,\nyeni"), b = c(1.5, NA, 1 / 3),
                      d = as.Date(c("2026-01-01", NA, "2026-02-02")),
                      f = factor(c("k", NA, "m")), l = c(TRUE, NA, FALSE), stringsAsFactors = FALSE)
  names(ascii)[2] <- "Tutar \"TL\""
  # Matris sütunu düz sütunlara açılır; write.table'ın as.matrix biçimlemesi (1/3 -> 0.3333333) uygulanmaz.
  duz <- ascii
  duz$m.p <- 1:3
  duz$m.r <- 4:6
  ascii$m <- matrix(1:6, 3, dimnames = list(NULL, c("p", "r")))
  beklenen <- utils::capture.output(utils::write.csv(duz, row.names = FALSE, na = ""))
  for (yerel in c(TRUE, FALSE)) {
    expect_identical(paste(satir(ascii, yerel), collapse = "\n"), paste(beklenen, collapse = "\n"))
  }

  # U+00DD ve U+00FE CP1254'te yoktur; write.csv yolu onları `<U+00DD>` yapıyordu.
  # UTF-8 dışı yol UTF-8 yoluyla bayt bayt aynıdır; karakter matrisi alanları tırnaklanır.
  veri <- data.frame(x = c(u(0xDD, 0x6D, 0x69, 0x72), u(0xC7, 0x61, 0x72, 0x15F, 0x131), NA,
                           paste0("a", u(0x1), "1", u(0x2), "b")), stringsAsFactors = FALSE)
  names(veri) <- u(0x15E, 0x75, 0x62, 0x65)
  veri$m <- matrix(c(u(0xFE), "a", "b", "c", "d", "e", "f", "g"), 4,
                   dimnames = list(NULL, c(u(0xFC), "y")))
  satirlar <- satir(veri, FALSE)
  expect_identical(charToRaw(satirlar[1]),
                   charToRaw(enc2utf8(paste0('"', u(0x15E, 0x75, 0x62, 0x65), '","m.', u(0xFC), '","m.y"'))))
  expect_identical(charToRaw(satirlar[2]),
                   charToRaw(enc2utf8(paste0('"', u(0xDD, 0x6D, 0x69, 0x72), '","', u(0xFE), '","d"'))))
  expect_identical(charToRaw(satirlar[5]),
                   charToRaw(enc2utf8(paste0('"a', u(0x1), "1", u(0x2), 'b","c","g"'))))
  if (isTRUE(l10n_info()[["UTF-8"]])) {
    expect_identical(paste(satirlar, collapse = "\n"), paste(satir(veri, TRUE), collapse = "\n"))
  }

  # Yazılan dosya üretim doğrulayıcısından geçer; değişen matris hücresi yakalanır.
  veri$n <- matrix(c(1.5, 2, 3, 4), 4, dimnames = list(NULL, "z"))
  yol <- file.path(.pk_export_dir(), "matris.csv")
  env$.pk_export_write_csv_bom(yol, veri)
  expect_true(isTRUE(env$pk_export_csv_verify(yol, veri)$ok))
  bozuk <- veri
  bozuk$m[1, 2] <- "X"
  expect_false(isTRUE(env$pk_export_csv_verify(yol, bozuk)$ok))

  # Sınıflı sütunun ASCII dışı metni de işaretlenip UTF-8 yazılır.
  sinifli <- data.frame(a = 1:2)
  sinifli$l <- I(list(u(0xDD, 0x6D, 0x69, 0x72), "x"))
  expect_true(grepl(u(0xDD, 0x6D, 0x69, 0x72), satir(sinifli, FALSE)[2], fixed = TRUE))
})

test_that("CSV matris, AsIs ve sınıflı sütunları yazıp doğrular; formül öncüsü etkisizleşir", {
  env <- .pk_export_env()
  u <- function(...) intToUtf8(c(...))
  yuvarlak <- function(df, ad, chunk_rows = env$.PK_CSV_CHUNK_ROWS) {
    yol <- file.path(.pk_export_dir(), ad)
    env$.pk_export_write_csv_bom(yol, df, chunk_rows = chunk_rows)
    list(yol = yol, ok = isTRUE(env$pk_export_csv_verify(yol, df)$ok),
         okunan = utils::read.csv(yol, colClasses = "character", check.names = FALSE,
                                  na.strings = character(0), encoding = "UTF-8", fileEncoding = "UTF-8-BOM"))
  }

  # Çok sütunlu matris yanındaki sayı tam duyarlılıkla yazılır (as.matrix biçimlemesi yok).
  pi_df <- data.frame(a = c("u", "v"), p = c(pi, 1))
  pi_df$m <- matrix(1:4, 2)
  r <- yuvarlak(pi_df, "pi.csv")
  expect_true(r$ok)
  expect_identical(names(r$okunan), c("a", "p", "m.1", "m.2"))
  expect_equal(as.numeric(r$okunan$p[1]), pi, tolerance = 1e-14)

  # AsIs matris başlık atamasında hata vermez.
  asis <- data.frame(a = 1:2)
  asis$m <- I(matrix(1:4, 2))
  expect_true(yuvarlak(asis, "asis.csv")$ok)

  # Karakter matrisi ve sınıflı listedeki ayırıcı, tırnak, satır sonu ve işaret baytları korunur.
  ozel <- c("a,b", "q\"z", "s\nt", paste0(u(0x1), "DD", u(0x2)))
  ayirici <- data.frame(a = 1:4)
  ayirici$m <- matrix(c(ozel, "x", "y", "z", "w"), 4)
  ayirici$l <- I(as.list(ozel))
  r <- yuvarlak(ayirici, "ayirici.csv")
  expect_true(r$ok)
  expect_identical(r$okunan$m.1, ozel)
  expect_identical(r$okunan$l, ozel)

  # Metne çevrilen sınıflı sütunda formül etkisizleşir; sayı olarak okunan değer korunur.
  formul <- data.frame(a = 1:3)
  formul$l <- I(list("=HYPERLINK(\"x\")", "-5", "@SUM(A1)"))
  formul$m <- matrix(c("=1+1", "b", "c", "+d", "e", "f"), 3)
  r <- yuvarlak(formul, "formul.csv")
  expect_true(r$ok)
  expect_identical(r$okunan$l, c("'=HYPERLINK(\"x\")", "-5", "'@SUM(A1)"))
  expect_identical(r$okunan$m.1, c("'=1+1", "b", "c"))
  expect_identical(r$okunan$m.2, c("'+d", "e", "f"))
  bozuk <- formul
  bozuk$l[[2]] <- "-6"
  expect_false(isTRUE(env$pk_export_csv_verify(r$yol, bozuk)$ok))

  # Parça sınırını aşan matrisli sonuç dilim dilim doğrulanır.
  buyuk <- data.frame(a = seq_len(7), s = sprintf("v%d,x", 1:7))
  buyuk$m <- matrix(as.numeric(1:14) / 3, 7)
  buyuk$l <- I(as.list(c(letters[1:6], "=a")))
  expect_true(yuvarlak(buyuk, "parca.csv", chunk_rows = 3L)$ok)
})

test_that("CSV dilimlerinde Latin-1 onarım kararı tam sütunda bir kez verilir", {
  testthat::skip_if_not_installed("withr")
  testthat::skip_if_not_installed("stringi")
  env <- .pk_export_env()
  u <- function(...) intToUtf8(c(...))
  # Sütun 1: ilk dilimde kanıtsız "Istanbul" (U+00DD ile), son dilimde ç kanıtı -> sütun uygun;
  # değer düzeyinde yalnız kendi kanıtı olan "Çarşı" onarılır, kanıtsız değer korunur.
  # Sütun 2: ilk dilimde "Sube Müdürü" (U+00DE ile), son dilimde İzlandaca "Reykjavík" -> hiçbiri onarılmaz.
  veri <- data.frame(
    Il = c(u(0xDD, 0x73, 0x74, 0x61, 0x6E, 0x62, 0x75, 0x6C), "Ankara", "Konya",
           u(0xC7, 0x61, 0x72, 0xFE, 0xFD)),
    Birim = c(u(0xDE, 0x75, 0x62, 0x65, 0x20, 0x4D, 0xFC, 0x64, 0xFC, 0x72, 0xFC), "Merkez", "Saha",
              u(0x52, 0x65, 0x79, 0x6B, 0x6A, 0x61, 0x76, 0xED, 0x6B)),
    stringsAsFactors = FALSE
  )
  dizin <- .pk_export_dir()
  artefakt <- withr::with_envvar(
    list(MERGEN_PK_EXPORT_MAX_ROWS = "2", MERGEN_PK_EXPORT_MAX_PARTS = NA_character_,
         MERGEN_PK_EXPORT_MAX_BYTES_MB = NA_character_),
    env$pk_export_build(veri, list(facts = list()), list(), base_name = "sentetik",
                        dir = dizin, format = "csv")
  )
  # Veri parçaları yan dosyalardan (Ozet/Bilgi) ayrı sayılır: 4 satır / 2 = 2 parça.
  veri_dosyalari <- Filter(function(f) !grepl("_(Ozet|Bilgi)_", f$name), artefakt$files)
  expect_length(veri_dosyalari, 2L)
  for (f in veri_dosyalari) {
    expect_identical(as.integer(f$rows), 2L)
    satirlar <- readLines(f$path, encoding = "UTF-8", warn = FALSE)
    expect_identical(length(satirlar[nzchar(satirlar)]), 3L)
  }
  metin <- paste(vapply(artefakt$files, function(f) {
    parca <- rawToChar(readBin(f$path, "raw", file.info(f$path)$size))
    Encoding(parca) <- "UTF-8"
    parca
  }, character(1)), collapse = "\n")
  expect_true(grepl(u(0xDD, 0x73, 0x74, 0x61, 0x6E, 0x62, 0x75, 0x6C), metin, fixed = TRUE))
  expect_true(grepl(u(0xC7, 0x61, 0x72, 0x15F, 0x131), metin, fixed = TRUE))
  expect_true(grepl(u(0xDE, 0x75, 0x62, 0x65, 0x20, 0x4D, 0xFC, 0x64, 0xFC, 0x72, 0xFC), metin, fixed = TRUE))
  expect_false(grepl(u(0x15E, 0x75, 0x62, 0x65), metin, fixed = TRUE))
})

test_that("CSV onarım kararı sütun SIRASINA bağlıdır ve metadata ham adla aranır", {
  testthat::skip_if_not_installed("withr")
  testthat::skip_if_not_installed("stringi")
  env <- .pk_export_env()
  u <- function(...) intToUtf8(c(...))
  # Aynı adlı iki sütun: ilki Türkçe kanıtlı ("Çalışan"), ikincisi İzlandaca "Ymir".
  veri <- data.frame(a = c(u(0xC7, 0x61, 0x6C, 0xFD, 0xFE, 0x61, 0x6E), "x", "y", "z"),
                     b = c(u(0xDD, 0x6D, 0x69, 0x72), "q", "w", "e"),
                     c = c(1, 2, 3, 4), stringsAsFactors = FALSE)
  # Üçüncü sütunun adı Latin-1 görüntüsüyle gelmiş: "Çarşı"; metadata aynı ham adı kullanır.
  ham_ad <- u(0xC7, 0x61, 0x72, 0xFE, 0xFD)
  names(veri) <- c("Ad", "Ad", ham_ad)
  meta <- list(column_meta = stats::setNames(list(list(label = "Toplam Adet", unit = "adet")), ham_ad))
  artefakt <- withr::with_envvar(
    list(MERGEN_PK_EXPORT_MAX_ROWS = "2", MERGEN_PK_EXPORT_MAX_PARTS = NA_character_,
         MERGEN_PK_EXPORT_MAX_BYTES_MB = NA_character_),
    env$pk_export_build(veri, list(facts = list()), list(), base_name = "sentetik",
                        dir = .pk_export_dir(), format = "csv", query = list(meta = meta))
  )
  veri_dosyalari <- Filter(function(f) !grepl("_(Ozet|Bilgi)_", f$name), artefakt$files)
  expect_length(veri_dosyalari, 2L)
  metin <- paste(vapply(artefakt$files, function(f) {
    parca <- rawToChar(readBin(f$path, "raw", file.info(f$path)$size))
    Encoding(parca) <- "UTF-8"
    parca
  }, character(1)), collapse = "\n")
  expect_true(grepl(u(0xC7, 0x61, 0x6C, 0x131, 0x15F, 0x61, 0x6E), metin, fixed = TRUE))
  expect_true(grepl(u(0xDD, 0x6D, 0x69, 0x72), metin, fixed = TRUE))
  expect_false(grepl(u(0x130, 0x6D, 0x69, 0x72), metin, fixed = TRUE))
  expect_true(grepl("Toplam Adet (adet)", metin, fixed = TRUE))
})

test_that("CSV onarım kararı sınırlı dilimlerle tam sütunda biriktirilir", {
  testthat::skip_if_not_installed("stringi")
  env <- .pk_export_env()
  u <- function(...) intToUtf8(c(...))
  calisan <- u(0xC7, 0x61, 0x6C, 0xFD, 0xFE, 0x61, 0x6E)
  veri <- data.frame(
    # Kanıt yalnız son dilimde -> uygun.
    a = c("x", "y", u(0xDD, 0x73, 0x74), calisan),
    # Kanıt ilk dilimde, yabancı harf (í) son dilimde -> uygun değil.
    b = c(calisan, "y", "z", u(0x52, 0x65, 0x79, 0x6B, 0x6A, 0x61, 0x76, 0xED, 0x6B)),
    c = c(1, 2, 3, 4), stringsAsFactors = FALSE
  )
  expect_identical(env$turkish_latin1_repair_columns(veri, chunk = 2L), c(TRUE, FALSE, FALSE))
  expect_identical(env$turkish_latin1_repair_columns(veri[0L, ], chunk = 2L), c(FALSE, FALSE, FALSE))
  # İptal dilimler arasında yoklanır; tarama yarıda kalırsa onarım yapılmaz.
  expect_identical(env$turkish_latin1_repair_columns(veri, stop_check = function() TRUE, chunk = 2L),
                   c(FALSE, FALSE, FALSE))
  # İlk dilimden sonra gelen iptal de kısmi kararı döndürmez.
  yoklama <- 0L
  expect_identical(env$turkish_latin1_repair_columns(veri, stop_check = function() {
    yoklama <<- yoklama + 1L
    yoklama > 1L
  }, chunk = 2L), c(FALSE, FALSE, FALSE))
})

test_that("mükerrer etiket yedeği onarılmış ham adı kullanır ve sıra eki benzersizdir", {
  testthat::skip_if_not_installed("stringi")
  env <- .pk_export_env()
  u <- function(...) intToUtf8(c(...))
  carsi <- u(0xC7, 0x61, 0x72, 0xFE, 0xFD)
  veri <- data.frame(x = 1, y = 2, stringsAsFactors = FALSE)
  names(veri) <- c(carsi, "Adet")
  meta <- list(column_meta = stats::setNames(list(list(label = "Toplam"), list(label = "Toplam")),
                                             c(carsi, "Adet")))
  basliklar <- env$.pk_export_apply_labels(veri, names(veri), meta)
  expect_identical(basliklar, c(u(0xC7, 0x61, 0x72, 0x15F, 0x131), "Adet"))

  veri2 <- data.frame(a = 1, b = 2, c = 3)
  names(veri2) <- c("A", "A", "A_2")
  basliklar2 <- env$.pk_export_apply_labels(veri2, names(veri2), list())
  expect_false(anyDuplicated(basliklar2) > 0L)
  expect_identical(basliklar2[c(1L, 3L)], c("A", "A_2"))
})


test_that("XLSX hazırlama hatası CSV yedeğine düşer ve ham hata fırlatmaz", {
  env <- .pk_export_env()
  eski <- env$pk_export_prepare_percent
  env$pk_export_prepare_percent <- function(data, meta, formatted = FALSE) {
    if (isTRUE(formatted)) stop("hazırlama hatası")
    eski(data, meta, formatted = formatted)
  }
  env$.pk_export_formatted_available <- function() TRUE
  sonuc <- env$pk_export_build(data.frame(adet = 1:4), list(facts = list()), list(),
                               base_name = "sentetik", dir = .pk_export_dir())
  expect_true(sonuc$status %in% c("ok", "csv_fallback"))
  expect_true(length(sonuc$files) > 0L)
  expect_true(all(vapply(sonuc$files, function(f) identical(f$format, "csv"), logical(1))))
})

# --- Geri okuma doğrulaması: sıradan veri CSV yedeğine düşmez -----------------

test_that("veritaban\u0131ndan gelen s\u0131radan de\u011ferler Excel dosyas\u0131n\u0131 d\u00fc\u015f\u00fcrmez", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")
  set.seed(7)
  n <- 1500L
  veriler <- list(
    "hesaplanm\u0131\u015f oran" = data.frame(Oran = stats::runif(n) * 100, Pay = 1 / seq_len(n)),
    "kenarda bo\u015fluk" = data.frame(Ad = c("Ay\u015fe ", " \u00c7a\u011fr\u0131", "\tI\u011fd\u0131r")),
    "yaln\u0131z bo\u015fluk" = data.frame(Kod = c("   ", "A1", "")),
    "ge\u00e7 dolan s\u00fctun" = data.frame(
      Not = c(rep(NA_character_, n), "ilk not"), Tutar = c(rep(NA_real_, n), 5),
      Bitis = c(rep(as.Date(NA), n), as.Date("2026-01-02"))
    ),
    "sondaki bo\u015f kay\u0131t" = data.frame(Not = c("a", NA, NA)),
    "mikrosaniyeli zaman" = data.frame(
      Zaman = as.POSIXct("2026-01-02 03:04:05", tz = "UTC") + c(0.0005004, 0.1234567)
    ),
    "eski tarih" = data.frame(Tarih = as.Date(c("1753-01-01", "2026-01-02"))),
    "sat\u0131r ba\u015f\u0131 kodu" = data.frame(Metin = c("a_x000D_b", "c"))
  )

  for (bicimli in unique(c(.pk_export_env()$.pk_export_formatted_available(), FALSE))) {
    env <- .pk_export_env()
    if (!bicimli) env$.pk_export_formatted_available <- function() FALSE
    for (ad in names(veriler)) {
      sonuc <- env$pk_export_build(veriler[[ad]], base_name = "sentetik", dir = .pk_export_dir())
      if (!bicimli && ad %in% c("yaln\u0131z bo\u015fluk", "sondaki bo\u015f kay\u0131t") &&
          identical(sonuc$status, "csv_fallback")) {
        # Biçimsiz yazıcı son boş satırı atarsa CSV nüfusu eksiksiz taşımalı.
        expect_identical(sonuc$format, "csv")
        satirlar <- readLines(sonuc$files[[1]]$path, warn = FALSE, encoding = "UTF-8")
        expect_length(satirlar, nrow(veriler[[ad]]) + 1L)
        okunan <- utils::read.csv(text = satirlar, colClasses = "character", blank.lines.skip = FALSE,
                                  na.strings = character())[[1]]
        beklenen <- veriler[[ad]][[1]]
        beklenen[is.na(beklenen)] <- ""
        expect_identical(okunan, beklenen)
        next
      }
      expect_identical(sonuc$status, "ok", info = sprintf("%s (bi\u00e7imli: %s)", ad, bicimli))
      expect_match(sonuc$format, "^xlsx")
      if (is.character(veriler[[ad]][[1]])) {
        okunan <- readxl::read_excel(sonuc$files[[1]]$path, trim_ws = FALSE,
          range = readxl::cell_limits(c(2L, 1L), c(nrow(veriler[[ad]]) + 1L, 1L)),
          col_names = FALSE, col_types = "text", .name_repair = "minimal")[[1]]
        beklenen <- veriler[[ad]][[1]]
        beklenen[!is.na(beklenen) & beklenen == ""] <- NA_character_
        expect_identical(okunan, beklenen)
      }
    }
  }
})

test_that("sayı karşılaştırması yuvarlama payını kabul eder, gerçek değişikliği yakalar", {
  env <- .pk_export_env()
  ayni <- env$.pk_export_numbers_match
  set.seed(11)
  x <- stats::runif(20000L) * 10^sample(-6:12, 20000L, replace = TRUE)

  expect_true(ayni(x, as.numeric(sprintf("%.16g", x)), 16L))
  expect_true(ayni(x, as.numeric(sprintf("%.15g", x)), 15L))
  expect_true(ayni(numeric(0), numeric(0), 16L))
  expect_false(ayni(Inf, 123, 16L))
  expect_false(ayni(Inf, -Inf, 16L))
  expect_false(ayni(9.87e12, 9.87e12 + 0.04, 15L))
  expect_false(ayni(1e15, 1e15 + 1, 16L))
  expect_false(ayni(1e12, 1e12 + 1, 15L))
  expect_false(ayni(1234567.891, 1234567.892, 16L))
  expect_false(ayni(c(1, 2), c(1, NA), 16L))
  expect_false(ayni(c(1, 2), 1, 16L))
})

test_that("çalışma kitabı biçimli yazılır: başlık bandı, donmuş satır, süzgeç ve biçimler", {
  skip_if_not_installed("writexl", "2.0.0")
  skip_if_not_installed("readxl")
  env <- .pk_export_env()
  veri <- cbind(.pk_export_data(5L), Tarih = as.Date("2026-03-01"), Puan = c(1.25, 2, 3, 4, 5))
  sonuc <- env$pk_export_build(veri, base_name = "sentetik", dir = .pk_export_dir(),
                               query = .pk_export_query())
  expect_identical(sonuc$format, "xlsx_formatted")

  klasor <- tempfile("kitap_")
  on.exit(unlink(klasor, recursive = TRUE), add = TRUE)
  utils::unzip(sonuc$files[[1]]$path, exdir = klasor)
  oku <- function(...) paste(readLines(file.path(klasor, "xl", ...), warn = FALSE, encoding = "UTF-8"),
                             collapse = "")
  sayfa <- oku("worksheets", "sheet1.xml")
  bicim <- oku("styles.xml")

  expect_false(grepl("#,##0.00##", bicim, fixed = TRUE))
  expect_match(sayfa, "state=\"frozen\"", fixed = TRUE)
  expect_match(sayfa, "<autoFilter", fixed = TRUE)
  expect_match(sayfa, "showGridLines=\"0\"", fixed = TRUE)
  for (beklenen in c("FF003087", "Segoe UI", "dd.mm.yyyy", "0.0%")) {
    expect_match(bicim, beklenen, fixed = TRUE, info = beklenen)
  }
})

test_that("Özet ve Bilgi sayfaları yalnızca bilinen değerleri, Türkçe adlarla yazar", {
  env <- .pk_export_env()
  olgu <- function(etiket, hesap, deger) {
    list(label = etiket, column = etiket, aggregation = hesap, value = deger, unit = "TL", n_finite = 4L)
  }
  ozet <- env$pk_export_summary_sheet(list(facts = list(
    olgu("Bütçe", "sum", 100), olgu("Gecikme", "mean", numeric(0))
  )))
  expect_identical(names(ozet), c("Ölçü", "Hesap", "Değer", "Birim", "Kayıt sayısı"))
  expect_identical(ozet[["Hesap"]], "Toplam")
  expect_identical(nrow(ozet), 1L)
  expect_identical(nrow(env$pk_export_summary_sheet(NULL)), 0L)

  bilgi <- env$pk_export_info_sheet(
    list(query_name = "Açık Riskler", authorized_rows = 7L), list()
  )
  expect_identical(bilgi[["Değer"]][bilgi$Alan == "Yetkiniz dâhilindeki kayıt"], "7")
  expect_false("Kullanıcı" %in% bilgi$Alan)
  expect_false(any(bilgi[["Değer"]] %in% c("", "-")))
})

test_that("kullanıcı dosyayı analiz adıyla görür, diskteki ad ASCII kalır", {
  skip_if_not_installed("readxl")
  skip_if_not_installed("writexl")
  env <- .pk_export_env()
  sonuc <- env$pk_export_build(.pk_export_data(3L), context = list(query_name = "Açık Risk Listesi"),
                               base_name = "Açık Risk Listesi", dir = .pk_export_dir())
  dosya <- sonuc$files[[1]]
  expect_identical(dosya$title, "Açık Risk Listesi.xlsx")
  expect_identical(iconv(dosya$name, "UTF-8", "ASCII"), dosya$name)
  expect_match(env$pk_compose_attachment_card(sonuc), "**Açık Risk Listesi.xlsx** Excel dosyası", fixed = TRUE)
  expect_match(env$.pk_export_disposition("a.xlsx", "Açık \"Risk\".xlsx"),
               "filename=\"a.xlsx\"; filename*=UTF-8''A%C3%A7%C4%B1k%20%22Risk%22.xlsx", fixed = TRUE)
  sonuc$files[[1]]$title <- "Plan [A].xlsx"
  expect_match(env$pk_compose_attachment_card(sonuc), "Plan &#91;A&#93;.xlsx", fixed = TRUE)
  expect_null(env$.pk_export_title(NULL, "xlsx"))
})

test_that("tablo notu sıralamayı sayı ve tarih için doğru sözcüklerle söyler", {
  env <- .pk_export_env()
  veri <- data.frame(Ad = c("a", "b"), Puan = c(2, 1), Bitis = as.Date(c("2026-02-01", "2026-01-01")))
  not <- function(sutun, yon) {
    env$pk_compose_markdown_table(veri, view = list(sorted_by = sutun, order = yon))
  }
  expect_match(not("Puan", "desc"), "Puan değerine göre büyükten küçüğe sıralı", fixed = TRUE)
  expect_match(not("Bitis", "asc"), "Bitis değerine göre eskiden yeniye sıralı", fixed = TRUE)
  expect_false(grepl("sıralı", env$pk_compose_markdown_table(veri), fixed = TRUE))
})

test_that("geri okuma beklenen dikdörtgen dışındaki satırı ve sütunu reddeder", {
  skip_if_not_installed("readxl")
  skip_if_not_installed("writexl")
  env <- .pk_export_env()
  veri <- data.frame(Ad = "A")
  plan <- list(parts = list(list(sheet = "Veri")))
  beklenen <- stats::setNames(list(veri, veri, veri),
    c("Veri", env$PK_EXPORT_SUMMARY_SHEET, env$PK_EXPORT_INFO_SHEET))
  yol <- tempfile(fileext = ".xlsx")
  on.exit(unlink(yol), add = TRUE)
  for (tablo in list(veri, rbind(veri, veri), cbind(veri, Fazla = 1))) {
    sayfalar <- beklenen
    sayfalar$Veri <- tablo
    writexl::write_xlsx(sayfalar, yol)
    sonuc <- env$pk_export_verify_file(yol, plan, beklenen)
    expect_identical(sonuc$ok, identical(tablo, veri))
    if (!sonuc$ok) expect_match(sonuc$reason, "beklenmeyen")
  }
})

test_that("denetim bilgisi süzgeçleri, yetkiyi ve hesaplanamayan toplamın nedenini korur", {
  env <- .pk_export_env()
  deger <- paste0("  A|B", intToUtf8(96L), "\t\n", strrep("X", 120L), " ")
  bilgi <- env$pk_export_info_sheet(list(
    filters = list(list(column = "Proje", operation = "exclude", values = deger)),
    timestamp = as.POSIXct("2026-06-03 12:45:23", tz = "UTC"),
    rls_scope = "Yetkili", resolved_values = c("Ada", "Kale")
  ), list(status = "ok", parts = list(list(sheet = "Kaynaklar"))))
  expect_true("03.06.2026 12:45:23" %in% bilgi[[2L]])
  expect_true(all(c(paste0("Proje exclude: ", deger), "Yetkili", "Ada, Kale",
                    "Kaynaklar") %in% bilgi[[2L]]))
  ozet <- env$pk_export_summary_sheet(list(facts = list(
    list(column = "Saat", aggregation = "mean", value = 0.01234, decimals = 5L),
    list(column = "Oran", aggregation = "sum", status = "unsafe", note = "Toplanamaz")
  )))
  expect_identical(attr(ozet, "pk_ondalik"), 5L)
  expect_identical(ozet$Durum[2], "unsafe")
  expect_identical(ozet[["Gerekçe"]][2], "Toplanamaz")
  expect_true(is.na(ozet[[3L]][2]))
  expect_match(env$.pk_export_disposition("a.xlsx", "A'(*)B.xlsx"),
               "A%27%28%2A%29B.xlsx", fixed = TRUE)
})

test_that("metin ve faktör eksikleriyle duyarlılığı belirsiz ölçü dosyada korunur", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("readxl")
  e <- .pk_export_env()
  d <- data.frame(Ad = c("Çınar", NA, " "), Grup = factor(c(NA, "Üretim", "Satış")), Fark = c(0.000001, 1, NA))
  f <- list(facts = list(list(column = "Fark", aggregation = "mean", value = 0.000001),
                         list(column = "Adet", aggregation = "count", value = 2, decimals = 0L)))
  expect_null(attr(e$pk_export_summary_sheet(f), "pk_ondalik"))
  a <- e$pk_export_build(d, f, dir = .pk_export_dir())
  expect_match(a$format, "^xlsx")
  y <- readxl::read_excel(a$files[[1]]$path, sheet = "Veri", trim_ws = FALSE)
  expect_true(is.na(y$Ad[2]) && is.na(y$Grup[1]))
  expect_equal(y$Fark[1], 0.000001)
})

test_that("denetim hücresi sığmadığında veri CSV olarak sunulur", {
  e <- .pk_export_env()
  k <- list(filters = list(list(column = "Ad", operation = "contains", values = strrep("A", 33000L))))
  a <- e$pk_export_build(data.frame(Ad = "Örnek"), context = k, dir = .pk_export_dir())
  expect_identical(a$format, "csv")
  expect_match(a$message, "Denetim bilgisi")
  expect_match(a$message, "Özet ve denetim")
  parcalar <- vapply(a$files, function(x) if (is.null(x$part)) "" else x$part, character(1))
  expect_true(all(c(e$PK_EXPORT_SUMMARY_SHEET, e$PK_EXPORT_INFO_SHEET) %in% parcalar))
  expect_true(all(vapply(a$files, function(x) isTRUE(file.size(x$path) > 0), logical(1))))
  bilgi <- a$files[[match(e$PK_EXPORT_INFO_SHEET, parcalar)]]$path
  expect_true(any(grepl(strrep("A", 33000L), readLines(bilgi, warn = FALSE), fixed = TRUE)))
})

test_that("geçersiz özet sınırı öne çıkan kaydı düşürmez", {
  e <- .pk_export_env()
  satir <- list(names = list(list(display = "Atlas")), facts = list(list(label = "Bütçe", display = "120")))
  paket <- list(highlights = list(sections = list(tam = list(satir))))
  for (sinir in list(NULL, NA_integer_, "hatalı")) {
    expect_match(e$pk_compose_facts_summary(list(), limit = sinir, packet = paket), "Atlas · Bütçe 120")
  }
})

test_that("Excel yerel saati ve Türkçe metni korur, yuvarlama bozulmayı gizlemez", {
  e <- .pk_export_env()
  x <- data.frame(Tarih = as.POSIXct("2026-01-01 08:00:00", tz = "Europe/Istanbul"),
                  Tutar = 2952.2943287156522, Ad = strrep("ş", 17000))
  a <- e$pk_export_build(x, dir = .pk_export_dir())
  expect_match(a$format, "^xlsx")
  y <- readxl::read_excel(a$files[[1]]$path, sheet = "Veri")
  expect_identical(format(y$Tarih, tz = "UTC", format = "%H:%M"), "08:00")
  expect_equal(y$Tutar, x$Tutar, tolerance = 1e-12)
  expect_identical(y$Ad, x$Ad)
  expect_false(e$.pk_export_numbers_match(x$Tutar, x$Tutar + 0.001, 16L))
  d <- data.frame(Tutar = 1002526893280446.5)
  csv <- e$pk_export_build(d, format = "csv", dir = .pk_export_dir())
  expect_identical(csv$format, "csv")
  expect_true(isTRUE(file.size(csv$files[[1]]$path) > 0))
  expect_equal(e$.pk_export_col_width("Ad", c(rep("Kısa", 500), strrep("Ş", 60))), 52)
})

test_that("CSV tarih-saat, satır sonu ve uzun sayıyı kayıpsız taşır", {
  e <- .pk_export_env()
  dizin <- .pk_export_dir()
  sira <- 0L
  yuvarlak <- function(df) {
    sira <<- sira + 1L
    yol <- file.path(dizin, paste0("tur", sira, ".csv"))
    e$.pk_export_write_csv_bom(yol, df)
    list(ok = e$pk_export_csv_verify(yol, df), yol = yol,
         okunan = utils::read.csv(yol, colClasses = "character", check.names = FALSE, na.strings = "",
                                 blank.lines.skip = FALSE, fileEncoding = "UTF-8-BOM"))
  }
  # Yalnız gece yarısı, saniye altı ve boş an aynı sütunda birbirini bozmaz.
  bas <- as.numeric(as.POSIXct("2024-01-01", tz = "Europe/Istanbul"))
  an <- as.POSIXct(bas + c(0, 46862, NA, 46862.123), tz = "Europe/Istanbul")
  r <- yuvarlak(data.frame(An = an, No = 1:4))
  expect_true(r$ok$ok, info = r$ok$reason)
  expect_true(startsWith(r$okunan$An[1], "2024-01-01"))
  expect_match(r$okunan$An[2], "13:01:02", fixed = TRUE)
  expect_true(is.na(r$okunan$An[3]))
  expect_match(r$okunan$An[4], "13:01:02.123", fixed = TRUE)
  # Windows satır sonu ve sütun adındaki satır sonu dosyayı geçersiz saydırmaz.
  veri <- data.frame(x = c("bir\r\niki\rüç", "dört"))
  names(veri) <- "Açıklama\r\nNotu"
  r <- yuvarlak(veri)
  expect_true(r$ok$ok, info = r$ok$reason)
  expect_identical(r$okunan[[1]][1], "bir\niki\nüç")
  # Parça sınırından sonra yalnız boş değer kalan sütun da doğrulanır.
  for (x in list(rep(c("x", NA), c(5000, 1)), rep(c(1.5, NA), c(5000, 3)), rep(c(NA, 1.5), c(1, 5000)))) {
    r <- yuvarlak(data.frame(A = x))
    expect_true(r$ok$ok, info = r$ok$reason)
    expect_identical(nrow(r$okunan), length(x))
  }
  # Büyük tutar kuruşuyla, küçük sayı ikilik artığı olmadan yazılır.
  sayi <- c(12345678901234.56, 0.1, 123456789012345.67, 9007199254740991)
  r <- yuvarlak(data.frame(A = sayi))
  expect_true(r$ok$ok, info = r$ok$reason)
  expect_identical(as.numeric(r$okunan$A), sayi)
  expect_identical(r$okunan$A[2], "0.1")
})
