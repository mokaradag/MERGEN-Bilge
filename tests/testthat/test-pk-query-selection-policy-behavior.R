# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-query-selection-policy-behavior.R
# Açıklama: Modelin bildirdiği eksiklerin (karşılanamayan ihtiyaç, eksik bilgi)
#           ne zaman durdurduğunu, ne zaman yalnızca açıklandığını ve sunulan
#           seçeneğe tıklandığında asıl sorunun korunduğunu doğrular.
#           Tamamen çevrimdışıdır; yetenek kipi her testte açıkça sabitlenir.
# ==============================================================================

testthat::local_edition(3)
pk_select_source_chain_for_tests()

.pk_politika_adaylar <- c("q001", "q002")

.pk_politika_cevap <- function(guven = 85L, karsilanamayan = "[]", eksik_bilgi = "null") {
  metin <- sprintf(
    paste0(
      '{"id":"q002","confidence":%d,"reason":"gerekce",',
      '"alternates":[{"id":"q001","confidence":20}],',
      '"requirements":{"entity":null,"measures":[],"dates":[],"dimensions":[],',
      '"group_by":[],"unsupported":%s},"missing_info":%s}'
    ),
    guven, karsilanamayan, eksik_bilgi
  )
  ayrisik <- pk_select_parse_pass_b(metin, .pk_politika_adaylar)
  stopifnot(isTRUE(ayrisik$ok))
  ayrisik
}

.pk_politika_karar <- function(...) {
  pk_select_decide(
    .pk_politika_cevap(...), .pk_politika_adaylar,
    pk_select_library_index(pk_select_test_library()), pk_select_config()
  )
}

test_that("yüksek güvende karşılanamayan ihtiyaç analizi durdurmaz, yanıtta açıklanır", {
  pk_select_with_env(character(0), {
    karar <- .pk_politika_karar(karsilanamayan = '["gecikme nedeni"]')
    expect_identical(karar$status, PK_SELECT_STATUS_AUTO)
    expect_identical(karar$query_id, "q002")
    expect_true(any(grepl("gecikme nedeni", karar$disclosures, fixed = TRUE)))
  })
})

test_that("yüksek güvende eksik bilgi analizi durdurmaz, daraltma önerisi olur", {
  pk_select_with_env(character(0), {
    karar <- .pk_politika_karar(eksik_bilgi = '"Hangi dönem?"')
    expect_identical(karar$status, PK_SELECT_STATUS_AUTO)
    expect_true(any(grepl("Hangi dönem?", karar$disclosures, fixed = TRUE)))
  })
})

test_that("güven eşiğinin altında aynı eksikler analizi durdurur", {
  pk_select_with_env(character(0), {
    expect_identical(
      .pk_politika_karar(guven = 30L, karsilanamayan = '["bordro"]')$status,
      PK_SELECT_STATUS_UNSUPPORTED_REQ
    )
    expect_identical(
      .pk_politika_karar(guven = 30L, eksik_bilgi = '"Hangi proje?"')$status,
      PK_SELECT_STATUS_MISSING_INFO
    )
  })
})

test_that("katı kipte güven ne olursa olsun eksik bildirimi reddedilir", {
  pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"), {
    expect_identical(
      .pk_politika_karar(guven = 99L, karsilanamayan = '["bordro"]')$status,
      PK_SELECT_STATUS_UNSUPPORTED_REQ
    )
    expect_identical(
      .pk_politika_karar(guven = 99L, eksik_bilgi = '"Hangi proje?"')$status,
      PK_SELECT_STATUS_MISSING_INFO
    )
  })
})

test_that("okunamayan güven ya da eşik değeri kapalı başarısız olur", {
  pk_select_with_env(character(0), {
    expect_true(pk_select_need_blocks(NA_integer_, 50L))
    expect_true(pk_select_need_blocks(NULL, 50L))
    expect_true(pk_select_need_blocks(80L, NULL))
    expect_true(pk_select_need_blocks(49L, 50L))
    expect_false(pk_select_need_blocks(50L, 50L))
  })
})

test_that("kullanıcının seçtiği analiz, saklanan eksikler yüzünden geri çevrilmez", {
  gereksinim <- .pk_politika_cevap(karsilanamayan = '["gecikme nedeni"]')$requirements
  sorgu <- pk_select_test_library()[[2]]

  pk_select_with_env(character(0), {
    kapi <- pk_select_confirmed_gate(sorgu, "q002", gereksinim)
    expect_null(kapi$decision)
    expect_true(any(grepl("gecikme nedeni", kapi$disclosures, fixed = TRUE)))
  })
  pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"), {
    kapi <- pk_select_confirmed_gate(sorgu, "q002", gereksinim)
    expect_identical(kapi$decision$status, PK_SELECT_STATUS_UNSUPPORTED_REQ)
  })
})

test_that("doğrulayıcı çökerse kullanıcının seçimi de kapalı başarısız olur", {
  gereksinim <- .pk_politika_cevap()$requirements
  hedef <- environment(pk_select_confirmed_gate)
  onceki <- hedef$pk_select_validate_requirements
  on.exit(assign("pk_select_validate_requirements", onceki, envir = hedef), add = TRUE)
  assign("pk_select_validate_requirements", function(...) stop("coktu"), envir = hedef)

  pk_select_with_env(character(0), {
    kapi <- pk_select_confirmed_gate(pk_select_test_library()[[2]], "q002", gereksinim)
    expect_identical(kapi$decision$status, PK_SELECT_STATUS_VALIDATOR_ERROR)
  })
})

test_that("sunulan seçeneğe tıklanınca asıl soru cevaplanır", {
  oturum <- list(userData = new.env(parent = emptyenv()))
  soru <- "Uzay programında geciken işler neler?"
  cipler <- list(list(id = "q002", name = "Sentetik Kaynak Atama Listesi"))

  pk_select_remember_offer(oturum, cipler, "s1", question = soru)
  karar <- pk_select_confirmed_decision(
    oturum, cipler[[1]]$name, pk_select_library_index(pk_select_test_library()), "s1"
  )
  expect_identical(karar$status, PK_SELECT_STATUS_AUTO)
  expect_identical(karar$effective_question, soru)

  secilen <- list(id = "q002", pk_effective_question = karar$effective_question)
  expect_identical(pk_select_effective_question(secilen, cipler[[1]]$name), soru)

  # Teklif kapanınca eski soru bir sonraki seçime TAŞINMAZ.
  pk_select_forget_offer(oturum, "s1")
  expect_null(pk_select_offer_requirements(oturum, "s1", field = "offer_question"))
})

test_that("asıl soru yoksa kullanıcının mesajı aynen kullanılır", {
  for (kayit in list(NULL, NA_character_, "", "   ")) {
    expect_identical(
      pk_select_effective_question(list(pk_effective_question = kayit), "mesaj"), "mesaj"
    )
  }
  expect_identical(pk_select_effective_question(NULL, "mesaj"), "mesaj")
})

test_that("teknik seçim ayrıntısı günlükte kalır, cevaba sade not gider", {
  aciklamalar <- c(
    pk_select_operator_note("düzey: dar; 900 / 1000 karakter"),
    pk_select_unverified_note("measure.fazla_mesai"),
    pk_select_unverified_note("dimension.program"),
    "Bu analizde yer almayabilir: fazla mesai tutarı."
  )
  secilen <- list(pk_selection = list(disclosures = aciklamalar))

  expect_identical(pk_select_disclosures(secilen), c(
    "Analizin, sorunuzdaki tüm ölçü ve kırılımları içerdiği doğrulanamadı.",
    "Bu analizde yer almayabilir: fazla mesai tutarı."
  ))
  # Adsız (eski biçim) açıklamalar düşmez; boşluk ve eksik değer düşer.
  expect_identical(pk_select_user_notes(c("a", NA, "  ", "a", "b")), c("a", "b"))
  expect_identical(pk_select_user_notes(NULL), character(0))
})

test_that("ortak sözcük azlığı doğru cevabın altına uyarı yazdırmaz", {
  # Model yüksek güvenle doğru analizi seçtiği hâlde cevap "sorunuzla tam
  # örtüşmeyebilir" notuyla bitiyordu; sinyal günlükte kalır, güveni düşürür.
  karar <- pk_select_with_env(character(0), pk_select_decide(
    list(ok = TRUE, id = "q001", confidence = 88L, reason = "gerekçe",
         alternates = list(list(id = "q002", confidence = 45L)), missing_info = NA_character_),
    c("q001", "q002"), pk_select_library_index(pk_select_test_library()), pk_select_config(),
    lexical = list(available = TRUE, rank = 4L, score = 0.01, disagrees = TRUE,
                   excluded_by_not_for = FALSE)
  ))
  expect_identical(karar$status, PK_SELECT_STATUS_AUTO)
  expect_lt(karar$effective_confidence, 88L)
  expect_true(any(grepl("Sözlüksel getirim", karar$disclosures, fixed = TRUE)))
  expect_length(pk_select_user_notes(karar$disclosures), 0L)
})

test_that("eksik yetenek beyanı olmayan sorguda da açıklanır", {
  # Metadata doldurulmamış kütüphanede not HER cevabın altında aynen çıkıyordu.
  kutuphane <- pk_select_test_library()
  kimlikler <- pk_select_capability_ids(pk_select_test_registry())
  karar_ver <- function(kutuphane) {
    beyan <- .pk_select_query_capabilities(kutuphane[[1]])
    istenen <- setdiff(kimlikler, beyan)[1]
    pk_select_decide(list(
      ok = TRUE, id = "q001", confidence = 95L, reason = "gerekçe",
      alternates = list(list(id = "q002", confidence = 20L)),
      requirements = list(entity = NULL, measures = istenen, dates = character(0),
                          dimensions = character(0), group_by = character(0),
                          unsupported = character(0)),
      missing_info = NA_character_
    ), c("q001", "q002"), pk_select_library_index(kutuphane), pk_select_config(),
    capability_ids = kimlikler)
  }
  pk_select_with_env(character(0), {
    beyanli <- karar_ver(kutuphane)
    kutuphane[[1]]$meta$column_meta <- NULL
    beyansiz <- karar_ver(kutuphane)
  })
  for (karar in list(beyanli, beyansiz)) {
    expect_identical(karar$capability_status, "capability_missing")
    expect_true("Doğrulanamayan alan türleri: ölçü" %in% pk_select_user_notes(karar$disclosures))
    expect_true(any(grepl("beyan etmiyor", karar$disclosures, fixed = TRUE)))
  }
  expect_true(PK_SELECT_UNVERIFIED_NOTE %in% pk_select_user_notes(beyanli$disclosures))
  expect_true(PK_SELECT_UNVERIFIED_NOTE %in% pk_select_user_notes(beyansiz$disclosures))
  expect_false(any(grepl("beyan etmiyor", pk_select_user_notes(beyansiz$disclosures), fixed = TRUE)))
})

test_that("analiz adı tek başına gerekli dönem bilgisini tamamlamaz", {
  oturum <- list(userData = new.env(parent = emptyenv()))
  kutuphane <- pk_select_library_index(pk_select_test_library())
  pk_select_remember_offer(oturum, list(list(id = "q002", name = "Kaynaklar")),
                           "s1", question = "Kaç kişi?", missing = "Hangi dönem?")
  sec <- function() pk_select_confirmed_decision(oturum, "Kaynaklar", kutuphane, "s1")
  pk_select_with_env(character(0), {
    karar <- sec()
    expect_identical(karar$status, PK_SELECT_STATUS_AUTO)
    expect_true(any(grepl("Hangi dönem?", pk_select_user_notes(karar$disclosures), fixed = TRUE)))
  })
  pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"), {
    expect_identical(sec()$status, PK_SELECT_STATUS_MISSING_INFO)
  })
})

test_that("tanımsız ve beyan edilmemiş kimlikler birlikte açıklanır", {
  pk_select_with_env(character(0), {
    gecis <- .pk_politika_cevap()
    gecis$requirements$measures <- "labor.planned_hours"
    gecis$requirements$dates <- "date.uydurma"
    karar <- pk_select_decide(gecis, .pk_politika_adaylar, pk_select_library_index(pk_select_test_library()),
                              pk_select_config())
    metin <- paste(karar$disclosures, collapse = " ")
    for (kimlik in c("labor.planned_hours", "date.uydurma")) expect_match(metin, kimlik, fixed = TRUE)
  })
})

test_that("bütün adaylar dışlanınca kısıtlama kalkmış sayılmaz", {
  kutuphane <- pk_select_library_index(pk_select_test_library())
  dizin <- pk_retrieval_build_index(pk_select_test_library())
  aday <- function(...) pk_select_degraded_candidates(dizin, "proje bütçesi", kutuphane, ...)
  expect_true(length(aday()) > 0L)
  expect_length(aday(restrict_ids = character(0), prior_query_id = "q001"), 0L)
})

test_that("kimliksiz ilk sorunun seçeneği tıklanabilir, dosya sayısı iletisi eşleşmeyi bozmaz", {
  s <- list(userData = new.env(parent = emptyenv()))
  ilk <- list(type = "user", content = "Bütçe")
  k <- pk_select_chat_key(list(ilk), s)
  pk_select_remember_offer(s, list(list(id = "q001", name = "Bütçe")), k, question = ilk$content)
  durum <- .pk_select_state_read(s)
  durum[[k]]$offer_message <- "m"
  .pk_select_state_write(s, durum, k)
  teklif <- list(id = "m", type = "ai", content = "Seçiniz")
  dosya <- list(type = "user", content = "Belge\n[ Toplam Dosya Sayısı: 1 ]")
  gecerli <- function(...) pk_teklif_gecerli(s, list(...), "m", "Bütçe", "1")
  expect_true(gecerli(ilk, teklif))
  expect_true(gecerli(dosya, ilk, teklif))
  expect_true(gecerli(ilk, dosya, teklif))
  expect_false(gecerli(list(type = "user", content = "Takvim"), teklif))
})
