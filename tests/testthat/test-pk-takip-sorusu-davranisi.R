# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-takip-sorusu-davranisi.R
# Açıklama: Takip sorularının ("bunların bütçesi", "ilk ikisi") önceki cevaba
#           doğru bağlandığını sınar: seçim adımı son cevabı görür, tam soru
#           sonraki adımlara iletilir ve kullanıcıya gösterilir.
# ==============================================================================

testthat::local_edition(3)

if (!exists("pk_select_test_library", mode = "function")) {
  source(file.path(resolve_repo_root_for_tests(), "tests", "testthat", "helper_pk_selection.R"),
         encoding = "UTF-8")
}
pk_select_source_chain_for_tests()

.takip_onceki_soru <- "En çok geciken 5 proje hangisi?"
.takip_etkin_soru <- "Peki bunların bütçesi ne? İlgili kayıtlar: Motor Test Standı, Bulut Göçü Önceki soru (yalnızca konu ve ölçü; koşul olarak yalnız Filtre geçerlidir): En çok geciken 5 proje hangisi? Filtre: [{\"column\":\"Program\",\"operation\":\"exact_match\",\"logic\":\"and\",\"values\":[\"Uzay\"]}]"
.takip_tam_soru <- "Motor Test Standı ve Bulut Göçü projelerinin bütçesi nedir?"

.takip_cevap <- function(dolgu = 0L) {
  paste0(
    "En çok geciken proje Motor Test Standı.\n\n",
    strrep("Ayrıntı cümlesi. ", dolgu),
    "\n\n| Proje | Gecikme |\n|---|---|\n| Motor Test Standı | 351 |\n| Bulut Göçü | 345 |",
    "\n\n---\n**Analiz Kaynağı**\nProje Takvim Performansı · 24 kayıt\nFiltre: Program \"Uzay\""
  )
}

.takip_gecmis <- function(soru = "Peki bunların bütçesi ne?", cevap = .takip_cevap()) {
  gecmis <- list(
    list(type = "user", content = .takip_onceki_soru),
    list(type = "ai", content = cevap),
    list(type = "user", content = soru)
  )
  attr(gecmis, "pk_scope") <- list(answer = digest::digest(enc2utf8(cevap), serialize = FALSE),
                                   filter = .pk_scope_filter(list(list(
                                     column = "Program", operation = "exact_match", values = "Uzay"))))
  gecmis
}

.takip_cfg <- function() {
  pk_select_normalize_config(list(
    timeout_sec = 20L, recall_n = 4L, min_confidence = 50L, min_margin = 15L,
    disagree_penalty = 0L, desc_chars = 220L, sample_chars = 120L, sample_n = 2L,
    history_turns = 2L, name_chars = 120L, keyword_chars = 160L, history_chars = 240L, answer_chars = 3000L,
    pass_b_chars = 24000L, pass_a_chars = 60000L
  ))
}

.takip_secim <- function(tam_soru = NULL, guven = 88L, ikinci = 20L) {
  govde <- list(
    reason = "gerekçe", id = "q002", confidence = guven,
    alternates = list(
      list(id = "q001", confidence = ikinci), list(id = "q003", confidence = 10L),
      list(id = "q004", confidence = 5L)
    ),
    requirements = list(
      entity = NULL, measures = list(), dates = list(), dimensions = list(),
      group_by = list(), unsupported = list()
    ),
    missing_info = NULL
  )
  if (!is.null(tam_soru)) {
    govde$context_names <- list("Motor Test Standı", "Bulut Göçü")
    govde$standalone_question <- tam_soru
    govde$dropped_conditions <- list()
  }
  as.character(jsonlite::toJSON(govde, auto_unbox = TRUE, null = "null"))
}

.TAKIP_ADAYLAR <- "{\"candidates\":[\"q002\",\"q001\",\"q003\",\"q004\"]}"

.takip_calistir <- function(yanitlar, gecmis = .takip_gecmis(), soru = "Peki bunların bütçesi ne?",
                            oturum = NULL) {
  if (!is.null(attr(gecmis, "pk_scope"))) {
    if (is.null(oturum)) oturum <- list(userData = new.env(parent = emptyenv()))
    anahtar <- pk_select_chat_key(gecmis, oturum)
    oturum$userData$pk_select_state[[anahtar]]$scope <- attr(gecmis, "pk_scope")
  }
  sahte <- pk_select_stub_llm(as.list(yanitlar))
  secilen <- NULL
  utils::capture.output(secilen <- pk_select_query_v2(
    soru, pk_select_test_library(), gecmis,
    session = oturum, llm_fn = sahte$fn, cfg = .takip_cfg()
  ))
  list(secilen = secilen, cagrilar = sahte$log$calls)
}

.takip_mesaj <- function(cagri) {
  paste(vapply(cagri$messages, function(m) as.character(m$content), character(1)), collapse = "\n")
}

test_that("seçim adımı son cevaptaki varlıkları ve kaynak bölümünü görür", {
  sonuc <- .takip_calistir(c(.TAKIP_ADAYLAR, .takip_secim(.takip_tam_soru)))
  for (cagri in sonuc$cagrilar) {
    metin <- .takip_mesaj(cagri)
    expect_match(metin, "Bulut Göçü", fixed = TRUE)
    expect_match(metin, "Proje Takvim Performansı", fixed = TRUE)
  }
})

test_that("oturuma özel dosya adresi seçim modeline gitmez", {
  cevap <- paste0(
    "Motor Test Standı en geciken proje.\n\n",
    "[**Liste.xlsx** Excel dosyası · 5 kayıt](session/gizli-oturum/dataobj/liste_xlsx?w=&nonce=abc)",
    "\n\n---\n**Analiz Kaynağı**\nProje Takvim Performansı · 5 kayıt"
  )
  sonuc <- .takip_calistir(
    c(.TAKIP_ADAYLAR, .takip_secim(.takip_tam_soru)), gecmis = .takip_gecmis(cevap = cevap)
  )
  for (cagri in sonuc$cagrilar) {
    metin <- .takip_mesaj(cagri)
    expect_match(metin, "Motor Test Standı en geciken proje.", fixed = TRUE)
    expect_match(metin, "Proje Takvim Performansı", fixed = TRUE)
    expect_false(grepl("gizli-oturum", metin, fixed = TRUE))
  }
})

test_that("uzun cevap sınırlanır ama kaynak bölümü ve filtre korunur", {
  baglam <- pk_select_follow_up_context(
    .takip_gecmis(cevap = .takip_cevap(2000L)), NULL, "q001", .takip_cfg(),
    user_prompt = "Peki bunların bütçesi ne?"
  )
  son <- baglam$turns[[length(baglam$turns)]]
  expect_identical(son$role, "assistant")
  expect_lte(nchar(son$content), .PK_SELECT_LAST_ANSWER_CHARS)
  expect_match(son$content, "Bulut Göçü", fixed = TRUE)
  expect_match(son$content, "Program \"Uzay\"", fixed = TRUE)

  # Son cevap dışındaki turlar kısa bütçede kalır.
  uzun_soru <- .takip_gecmis()
  uzun_soru[[1]]$content <- strrep("çok uzun soru ", 200L)
  baglam <- pk_select_follow_up_context(
    uzun_soru, NULL, "q001", .takip_cfg(), user_prompt = "Peki bunların bütçesi ne?"
  )
  expect_lte(nchar(baglam$turns[[1]]$content), 250L)
})

test_that("tam soru istemi yalnızca önceki konuşma varken eklenir", {
  takip <- .takip_calistir(c(.TAKIP_ADAYLAR, .takip_secim(.takip_tam_soru)))
  ilk <- .takip_calistir(
    c(.TAKIP_ADAYLAR, .takip_secim()),
    gecmis = list(list(type = "user", content = "Bütçe nedir?")), soru = "Bütçe nedir?"
  )
  for (alan in c("context_names", "standalone_question")) {
    expect_match(takip$cagrilar[[2]]$system, alan, fixed = TRUE)
    expect_false(grepl(alan, ilk$cagrilar[[2]]$system, fixed = TRUE))
  }
})

test_that("takip sorusu sonraki adımlara adlarıyla tamamlanmış gider", {
  sonuc <- .takip_calistir(c(.TAKIP_ADAYLAR, .takip_secim(.takip_tam_soru)))
  expect_identical(sonuc$secilen$id, "q002")
  expect_identical(
    pk_select_effective_question(sonuc$secilen, "Peki bunların bütçesi ne?"), .takip_etkin_soru
  )
})

test_that("bozuk tam soruda bildirilen kayıtlar sessizce düşürülemez", {
  soru <- "Peki bunların bütçesi ne?"
  for (deger in list(NULL, "", "   ", soru, .PK_SELECT_FULL_QUESTION_SAMPLE, strrep("a", 1200L),
                     list("dizi", "değer"), 42L)) {
    yanit <- .takip_secim(deger)
    sonuc <- .takip_calistir(c(.TAKIP_ADAYLAR, yanit, yanit))
    if (identical(deger, soru)) {
      expect_match(sonuc$secilen$pk_effective_question, "Motor Test Standı")
    } else {
      expect_null(sonuc$secilen$id)
      expect_length(sonuc$secilen$pk_chips, 0L)
    }
  }

  # Önceki konuşma yokken model yine de alan üretirse kullanılmaz.
  ilk <- .takip_calistir(
    c(.TAKIP_ADAYLAR, .takip_secim(.takip_tam_soru)),
    gecmis = list(list(type = "user", content = "Bütçe nedir?")), soru = "Bütçe nedir?"
  )
  expect_identical(pk_select_effective_question(ilk$secilen, "Bütçe nedir?"), "Bütçe nedir?")
})

test_that("takip sorusu seçeneklerle sonuçlanırsa tıklama tam soruyu cevaplar", {
  oturum <- list(userData = new.env(parent = emptyenv()))
  ret <- .takip_calistir(
    c(.TAKIP_ADAYLAR, .takip_secim(.takip_tam_soru, guven = 40L)), oturum = oturum
  )$secilen
  expect_identical(ret$pk_selection$status, PK_SELECT_STATUS_LOW_CONFIDENCE)

  expect_identical(attr(ret$pk_chips, "sohbet"), pk_select_chat_key(.takip_gecmis(), oturum))
  secenek <- ret$pk_chips[[1]]
  gecmis <- c(.takip_gecmis(), list(
    list(type = "ai", content = ret$refusal_message), list(type = "user", content = secenek$name)
  ))
  secilen <- .takip_calistir(character(0), gecmis = gecmis, soru = secenek$name, oturum = oturum)$secilen
  expect_identical(secilen$id, secenek$id)
  expect_identical(pk_select_effective_question(secilen, secenek$name), .takip_etkin_soru)
})

test_that("kendi puanlarıyla çelişen seçim bir kez onarılır", {
  # Seçilene 35, başka adaya 65 verilmiş: gerekçe ile kimlik uyuşmuyor.
  celiskili <- .takip_secim(.takip_tam_soru, guven = 35L, ikinci = 65L)
  onarilan <- .takip_calistir(c(.TAKIP_ADAYLAR, celiskili, .takip_secim(.takip_tam_soru)))
  expect_length(onarilan$cagrilar, 3L)
  expect_match(.takip_mesaj(onarilan$cagrilar[[3]]), "Celiski", fixed = TRUE)
  expect_identical(onarilan$secilen$id, "q002")

  # Çelişen seçim geri yüklenmez.
  for (ikinci in list("bozuk", celiskili)) {
    ret <- .takip_calistir(c(.TAKIP_ADAYLAR, celiskili, ikinci))$secilen
    expect_identical(ret$pk_selection$status, PK_SELECT_STATUS_MALFORMED)
    expect_gt(length(ret$pk_chips), 0L)
  }
})

test_that("cevabın altında sorunun nasıl anlaşıldığı yazar", {
  if (!exists("pk_build_provenance_footer", mode = "function")) {
    source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_provenance.R"), encoding = "UTF-8")
  }
  koken <- list(query_name = "Bütçe Analizi", filter_status = "ok", outcome = "Basarili",
                authorized_rows = 10L, filtered_rows = 2L)
  expect_false(grepl("Cevaplanan soru", pk_build_provenance_footer(koken), fixed = TRUE))
  koken$answered_question <- .takip_tam_soru
  expect_match(pk_build_provenance_footer(koken), paste0("Cevaplanan soru: ", .takip_tam_soru), fixed = TRUE)
  # Modele giden koşul yazımı kullanıcıya gösterilmez.
  baglam <- list(turns = list(list(role = "user", content = "Uzay bütçesi"), list(role = "assistant", content = "Toplam 10.")),
    answer_body = "Toplam 10.", scope_known = TRUE, source_filter = .pk_scope_filter(list(list(column = "Program", operation = "in", values = "Uzay"))))
  koken$answered_question <- pk_select_full_question("Uzay kaynakları", baglam, "Peki kaynakları?", list(), list())
  expect_match(koken$answered_question, '"Uzay"', fixed = TRUE)
  kunye <- pk_build_provenance_footer(koken)
  expect_match(kunye, "Cevaplanan soru: Peki kaynakları? Önceki soru: Uzay bütçesi", fixed = TRUE)
  expect_false(grepl("column", kunye, fixed = TRUE))
})

test_that("aynı adlı eski düğme güncel teklifi tüketemez", {
  ortam <- new.env(parent = environment())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_async_lifecycle.R"),
         encoding = "UTF-8", local = ortam)
  oturum <- list(userData = new.env(parent = emptyenv()), sendCustomMessage = function(...) NULL)
  secim <- list(list(id = "q002", name = "Kaynaklar"))
  attr(secim, "sohbet") <- "sohbet"
  for (id in c("eski", "yeni")) {
    pk_select_remember_offer(oturum, secim, "sohbet", question = paste("Soru", id))
    expect_true(ortam$mergen_pk_emit_chips(list(session = oturum), secim, id))
  }
  mesajlar <- list(list(id = "eski"), list(id = "yeni"))
  expect_false(pk_teklif_gecerli(oturum, mesajlar, "eski", "Kaynaklar"))
  expect_false(pk_teklif_gecerli(oturum, mesajlar, "yeni", "Başka"))
  expect_false(pk_teklif_gecerli(NULL, mesajlar, "yeni", "Kaynaklar"))
  expect_true(pk_teklif_gecerli(oturum, mesajlar, "yeni", "Kaynaklar"))
  expect_identical(pk_select_resolve_user_choice(oturum, "1", "sohbet"), "q002")
  expect_identical(pk_select_offer_requirements(oturum, "sohbet", "offer_question"), "Soru yeni")
})

test_that("seçenek sırası yalnız bağlı iletide ve aynı adlı sunucu adayıyla geçerlidir", {
  ortam <- new.env(parent = environment())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_async_lifecycle.R"),
         encoding = "UTF-8", local = ortam)
  s <- list(userData = new.env(parent = emptyenv()))
  cips <- list(list(id = "a", name = "Kaynak"), list(id = "b", name = "Kaynak"))
  attr(cips, "sohbet") <- "s"
  pk_select_remember_offer(s, cips, "s", question = "Soru")
  expect_true(ortam$mergen_pk_emit_chips(list(session = s, emit_chips_fn = function(...) TRUE), cips, "m"))
  for (i in c("1", "2")) expect_true(pk_teklif_gecerli(s, list(list(id = "m")), "m", "Kaynak", i))
  for (i in c("0", "3", "b")) expect_false(pk_teklif_gecerli(s, list(list(id = "m")), "m", "Kaynak", i))
  expect_false(pk_teklif_gecerli(s, list(list(id = "n")), "m", "Kaynak", "1"))
  expect_identical(pk_select_resolve_user_choice(s, "2", "s"), "b")
})

test_that("modelin eklediği dönem ve doğrulanmayan ad etkin soruya giremez", {
  b <- list(turns = list(list(role = "assistant", content = "Atlas ve Bora")))
  expect_identical(pk_select_full_question("Atlas tutarı > 300 ve 2030 yılı", b, "Tutarı > 300 mü?", list("Atlas")),
                   "Tutarı > 300 mü? İlgili kayıtlar: Atlas")
  expect_true(is.na(pk_select_full_question("Elma bütçesi", b, "Tutarı?", list("Elma"))))
  expect_true(is.na(pk_select_full_question("Elma bütçesi", b, "Tutarı?", list())))
})

test_that("ileti kimliği eşleşse de farklı söyleşinin teklifi seçilemez", {
  s <- list(userData = new.env(parent = emptyenv()))
  ilk <- list(id = "a", type = "user", content = "Bütçe")
  k <- pk_select_chat_key(list(ilk), s)
  secim <- list(list(id = "q001", name = "Bütçe"))
  pk_select_remember_offer(s, secim, k, question = ilk$content)
  durum <- .pk_select_state_read(s)
  durum[[k]]$offer_message <- "m"
  .pk_select_state_write(s, durum, k)
  teklif <- list(id = "m", type = "ai", content = "Seçiniz")
  expect_true(pk_teklif_gecerli(s, list(ilk, teklif), "m", "Bütçe", "1"))
  ilk$id <- "b"
  expect_false(pk_teklif_gecerli(s, list(ilk, teklif), "m", "Bütçe", "1"))
})

test_that("geçmişin her turunda indirme adresi çıkarılır ve tablo kaynağın önüne geçer", {
  yanit <- paste0(strrep("Açıklama ", 20), "\nProje | Bütçe\nZEYTIN-A | 100\nKAVAK-B | 80",
                  .PK_SELECT_SOURCE_MARK, "**\n", strrep("Künye ", 40))
  g <- .takip_gecmis(cevap = yanit)
  g[[1]]$content <- "Bütçe\nsession/gizli/dataobj/dosya"
  b <- pk_select_follow_up_context(g, NULL, "q001", .takip_cfg(), user_prompt = g[[3]]$content)
  expect_false(grepl("gizli", b$turns[[1]]$content))
  expect_match(b$turns[[2]]$content, "ZEYTIN-A.*KAVAK-B")
  expect_lte(nchar(b$turns[[2]]$content), .PK_SELECT_LAST_ANSWER_CHARS)
  expect_match(b$turns[[2]]$content, "KAVAK-B")
})

test_that("bozuk takip yanıtı kapsamı eksik bir onaya dönüşmez", {
  ret <- .takip_calistir(c(.TAKIP_ADAYLAR, "{", "{"))$secilen
  expect_length(ret$pk_chips, 0L)
  expect_match(ret$refusal_message, "bağlantıyı doğrulayamadım")
  expect_match(pk_select_refusal_message(list(message_tr = "Eksik bilgi", missing_info = "Hangi yıl?")),
               "Hangi yıl?", fixed = TRUE)
})

test_that("kaynak metni açı ayraçlarını ve alternatif filtreleri olduğu gibi gösterir", {
  e <- new.env(parent = environment())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_provenance.R"), local = e, encoding = "UTF-8")
  etiket <- e$.pk_footer_sanitize("A < B & C > D", 80L, duz = TRUE)
  expect_identical(etiket, "A &lt; B &amp; C &gt; D")
  for (islem in c("contains", "starts_with", "not_contains")) {
    yazi <- e$.pk_footer_filter_text(list(operation = islem, column = "Ad", values = c("Atlas", "Bora")))
    expect_match(yazi, '"Atlas" veya "Bora"', fixed = TRUE)
  }
})

test_that("çelişkili puanlar katı kipte karşılanamayan koşulu onaylanabilir kılmaz", {
  pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"), {
    y <- .takip_secim(.takip_tam_soru, guven = 35L, ikinci = 65L)
    zor <- sub('"unsupported":[]', '"unsupported":["bordro"]', y, fixed = TRUE)
    expect_false(identical(y, zor))
    for (son in list(y, zor, "{")) {
      deneme <- .takip_calistir(c(.TAKIP_ADAYLAR, zor, son))
      expect_length(deneme$cagrilar, 3L)
      ret <- deneme$secilen
      expect_length(ret$pk_chips, 0L)
      expect_identical(ret$pk_selection$status, PK_SELECT_STATUS_MALFORMED)
    }
  })
})

test_that("ilk üç aday sınırı dışlanan alternatiflerin ardından uygulanır", {
  kutuphane <- pk_select_library_index(pk_select_test_library())
  b <- pk_select_parse_pass_b(.takip_secim(), names(kutuphane))
  uygun <- setdiff(names(kutuphane), "q001")
  cipler <- pk_select_ranked_chips(b, uygun, kutuphane)
  expect_setequal(vapply(cipler, function(x) x$id, character(1)), c("q002", "q003", "q004"))
})

test_that("aynı projenin yalnız doğrulanan yılındaki bütçesi toplama girer", {
  ham <- "Bunların toplam bütçesi nedir?"
  veri <- data.frame(Ad = c("Alfa", "Alfa", "Alfa2"), Yil = c(2024, 2025, 2024), Butce = c(12, 104, 42))
  for (onceki in list(list(list(role = "user", content = "2024 projeleri")))) {
    b <- list(turns = c(onceki, list(list(role = "assistant", content = "2024 · Alfa"))))
    soru <- pk_select_full_question("2024 Alfa bütçesi nedir?", b, ham, list("Alfa"))
    expect_match(soru, "2024")
    expect_match(soru, "İlgili kayıtlar: Alfa", fixed = TRUE)
    e <- new.env(parent = environment())
    for (ad in c("query_meta_schema", "query_meta_access", "filter_compile", "filter_group",
                 "filter_policy", "analysis_filters_v2")) {
      source(file.path(resolve_repo_root_for_tests(), "R", paste0("helpers_pk_", ad, ".R")), local = e, encoding = "UTF-8")
    }
    q <- list(meta = list(column_meta = list(Butce = list(role = "measure", additive = TRUE),
      Ad = list(role = "dimension", filterable = TRUE), Yil = list(role = "dimension", filterable = TRUE))))
    f <- list(list(column = "Ad", operation = "exact_match", value = "Alfa"))
    if (grepl("2024", soru)) f[[2]] <- list(column = "Yil", operation = "exact_match", value = "2024")
    sonuc <- e$pk_apply_row_filters_v2(veri, list(filters = f, aggregation = "sum",
      focus = list(columns = "Butce")), q)
    expect_equal(sonuc$Butce, 12)
    expect_true(is.na(pk_select_full_question("Alfa", b, ham, list("Alf"))))
  }
  b <- list(turns = list(list(role = "assistant", content = "Alfa 2024 ve 2025")))
  expect_true(is.na(pk_select_full_question("Alfa 2024", b, ham, list("Alfa"))))
})

test_that("kaynak satırı tek başına kanıt değildir ve eski kapsam yeni soruya geçmez", {
  g <- .takip_gecmis()
  attr(g, "pk_scope") <- NULL
  b <- pk_select_follow_up_context(g, NULL, "q001", .takip_cfg(), user_prompt = g[[3]]$content)
  expect_true(is.na(pk_select_full_question(.takip_tam_soru, b, g[[3]]$content, list("Bulut Göçü"))))
  expect_null(pk_select_full_question("Tüm ekipler?", b, "Tüm ekipler", list()))
  b <- list(turns = list(list(role = "assistant", content = "Alfa 2024")))
  expect_true(is.na(pk_select_full_question("2024 Alfa bütçesi", b, "Bütçesi?", list("Alfa"))))
  b$turns[[1]]$content <- "Plan &#91;A&#93; ve A|B, İpek, P12345"
  for (ad in c("91", "P123", "A/B")) expect_true(is.na(pk_select_full_question(ad, b, "Hangisi?", list(ad))))
  expect_match(pk_select_full_question("İpek", b, "Kim?", list("I\u0307pek")), "Kim", fixed = TRUE)
  expect_true(is.na(pk_select_full_question("A|B", b, "Hangisi?", list("İpek"))))
})

test_that("takip kapsamı özne ve sorumluyu birlikte tutar, görüntülenen filtreyi yürütmez", {
  b <- list(turns = list(list(role = "user", content = "Riskleri göster"),
    list(role = "assistant", content = "1. R7 · Ali Demir")))
  soru <- "İlk riskin sorumlusu kim ve başka hangi riskleri var?"
  tam <- "R7 riskinin sorumlusu kim ve Ali Demir başka hangi risklerden sorumlu?"
  etkin <- pk_select_full_question(tam, b, soru, list("R7", "Ali Demir"))
  expect_match(etkin, "R7, Ali Demir", fixed = TRUE)
  expect_true(is.na(pk_select_full_question("R8 riskinin sahibi", b, soru, list("R7"))))
  f <- list(list(column = "Ad", operation = "equals", values = "A,B", logic = "or"))
  json <- sub("^Filtre: ", "", .pk_scope_filter(f))
  expect_identical(jsonlite::fromJSON(json, simplifyVector = FALSE)[[1]]$values, list("A,B"))
  expect_true(is.na(.pk_scope_filter(structure(f, nested = TRUE))))
  b$source_filter <- NA_character_
  expect_true(is.na(pk_select_full_question(tam, b, soru, list("R7", "Ali Demir"))))
})

test_that("bağımsız çok satırlı istek ve adres geçmiş onarımını tetiklemez", {
  b <- list(turns = list(list(role = "assistant", content = "Eski yanıt")))
  for (s in c("İstanbul\nbütçesi?", "https://example.invalid/a kaydı")) {
    expect_null(pk_select_full_question(s, b, s, list()))
    expect_true(is.na(pk_select_full_question(s, b, "Farklı soru", list())))
  }
})

test_that("takipte değişen dönem eski koşulu yeniler ve diğer koşula dokunmaz", {
  f <- .pk_scope_filter(list(list(column = "Yil", operation = "equals", values = "2025"),
                             list(column = "Ekip", operation = "equals", values = "Alfa")))
  b <- list(turns = list(list(role = "user", content = "2025 Alfa bütçesi"),
                        list(role = "assistant", content = "Alfa")), source_filter = f)
  etkin <- pk_select_full_question("2024 Alfa bütçesi", b, "Peki 2024 için?", list("Alfa"),
                                   list(list(no = 1L, evidence = "2024")), list(1L))
  expect_match(etkin, "2024")
  expect_match(etkin, "Ekip")
  expect_true(is.na(pk_select_full_question("2026 Alfa bütçesi", b, "Peki bu yıl?", list("Alfa"), list())))
  expect_false(grepl("2025", etkin))
  expect_false(grepl("2025", .pk_select_agreement_text("Peki 2024 için?", b)))
  # Bildirim yoksa, bilinmeyen koşulu gösteriyorsa ya da dayanağı soruda yoksa kapsam tahmin edilmez.
  for (d in list(NULL, list("Yil"), list(no = 1L, evidence = "2024"), list(list(no = 3L, evidence = "2024")),
                 list(list(no = 1L)), list(list(no = 1L, evidence = "2023"))))
    expect_true(is.na(pk_select_full_question("2024 Alfa bütçesi", b, "Peki 2024 için?", list("Alfa"), d)))
})

test_that("yalnız kayıt olguları göndermeye kanıt olur ve ilişki filtreye ulaşır", {
  e <- new.env(parent = environment())
  for (dosya in c("packet_context_facts", "query_selection_scope", "query_selection_history"))
    source(file.path(resolve_repo_root_for_tests(), "R", paste0("helpers_pk_", dosya, ".R")),
           local = e, encoding = "UTF-8")
  cevap <- "R7 · Ali Demir\nEk metin Bora"
  k <- list(records = c("tam/1" = "R7", "tam/1" = "Ali Demir"), answer = digest::digest(enc2utf8(cevap), serialize = FALSE))
  b <- e$.pk_select_answer_scope(paste0(cevap, "\n"), k)
  expect_identical(b$records, k$records)
  b$turns <- list(list(role = "assistant", content = cevap))
  tam <- "R7 dışında Ali Demir hangi risklerden sorumlu?"
  expect_match(e$pk_select_full_question(tam, b, "Başka hangi riskleri var?", list("R7", "Ali Demir")),
               "R7, Ali Demir (aynı kayıtta)", fixed = TRUE)
  expect_true(is.na(e$pk_select_full_question("Bora bütçesi", b, "Bütçesi?", list("Bora"))))
  names(b$records)[2] <- "tam/2"
  expect_false(grepl("aynı kayıtta", e$pk_select_full_question(tam, b, "Başka hangi riskleri var?",
                                                              list("R7", "Ali Demir")), fixed = TRUE))
  expect_null(e$.pk_select_answer_scope(paste0(cevap, " ek"), k)$records)
})

test_that("başlatılan yeni seçim son teslim edilmiş yanıtın kapsamını silmez", {
  s <- list(userData = new.env(parent = emptyenv()))
  s$userData$pk_select_state <- list(oda = list(scope = list(answer = "son")))
  pk_select_commit_selection(list(id = "q002", pk_pending_chat_key = "oda", pk_original_question = "Yeni"), s)
  expect_identical(.pk_select_state_read(s)$oda$scope$answer, "son")
  expect_identical(.pk_select_state_read(s)$oda$pending_scope$question, "Yeni")
})

test_that("derin analizde filtresiz başarı da ortak kapsamı sınırlar", {
  e <- new.env(parent = environment())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_deep_analysis_reconcile.R"),
         local = e, encoding = "UTF-8")
  e$pk_analysis_observe <- function(...) ""
  e$pk_provenance_stash <- function(..., filters) filters
  for (sira in list(1:2, 2:1)) {
    g <- e$pk_deep_observation_helpers(NULL, NULL, "u", "s", "r", Sys.time())
    kosullar <- list(list(), list(list(column = "Ad", operation = "equals", values = "Alfa")))
    for (i in sira) g$observe(list(outcome = "Basarili", filters = kosullar[[i]]))
    expect_true(is.na(.pk_scope_filter(g$stash("g"))))
  }
})

test_that("onarım başka sorguyu seçerse reddedilen sorgunun eksiği taşınmaz", {
  pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"), {
    y <- .takip_secim(.takip_tam_soru, guven = 35L, ikinci = 65L)
    y <- sub('"unsupported":[]', '"unsupported":["bordro"]', y, fixed = TRUE)
    y <- sub("gecici", "q001", sub("q001", "q002", sub("q002", "gecici", y)))
    deneme <- .takip_calistir(c(.TAKIP_ADAYLAR, y, .takip_secim(.takip_tam_soru)))
    expect_length(deneme$cagrilar, 3L)
    expect_identical(deneme$secilen$id, "q002")
  })
})

test_that("eski tek değerli motorun uygulamadığı koşul takipte ve künyede görünmez", {
  e <- new.env(parent = environment())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_provenance.R"), local = e, encoding = "UTF-8")
  for (islem in c("exact_match", "contains")) {
    f <- list(operation = islem, column = "Grup", value = c("Alfa", "Bora"))
    expect_false(grepl("Bora", .pk_scope_filter(list(f))))
    expect_false(grepl("Bora", e$.pk_footer_filter_text(f)))
    f$values <- f$value
    expect_match(.pk_scope_filter(list(f)), "Bora")
    expect_match(e$.pk_footer_filter_text(f), "Bora")
  }
})

test_that("onarım yanıtı alınamazsa takip sorusunun amacı korunur", {
  # İlk yanıt puan çelişkisi taşır, ikinci yanıt bozuk ya da hatalıdır.
  celiskili <- .takip_secim(.takip_tam_soru, guven = 40L, ikinci = 90L)
  beklenen <- NULL
  for (ikinci in list("{", simpleError("zaman aşımı"))) {
    g <- .takip_gecmis()
    s <- list(userData = new.env(parent = emptyenv()))
    k <- pk_select_chat_key(g, s)
    s$userData$pk_select_state[[k]]$scope <- attr(g, "pk_scope")
    sonuc <- NULL
    llm <- pk_select_stub_llm(list(.TAKIP_ADAYLAR, celiskili, ikinci))
    utils::capture.output(sonuc <- pk_select_run("Peki bunların bütçesi ne?", pk_select_test_library(), g,
      llm_fn = llm$fn, cfg = .takip_cfg()))
    # Onarım çağrısı gerçekten yapılmıştır.
    expect_length(llm$log$calls, 3L)
    expect_match(sonuc$intent, .takip_onceki_soru, fixed = TRUE)
  }
})

test_that("tam soruda ham yuva ve tek ayraç reddedilir, ayraçlı kayıt adı kabul edilir", {
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_packet_context_facts.R"), encoding = "UTF-8", local = globalenv())
  sor <- function(tam, adlar = list(), cevap = "Motor pahalı.", kayitlar = NULL) pk_select_full_question(tam, list(
    turns = list(list(role = "user", content = "Pahalı projeler"), list(role = "assistant", content = cevap)),
    source_filter = character(), records = kayitlar, scope_known = TRUE), "Bunun bütçesi?", adlar, list())
  for (bozuk in c("{{fact:x}} projesinin bütçesi", "{Motor projesinin bütçesi", "Motor} projesinin bütçesi"))
    expect_true(is.na(sor(bozuk)), info = bozuk)
  expect_false(is.na(sor("Pahalı projelerin bütçesi")))
  # Ad yanıtta Markdown kaçışıyla durur, modelin yazdığı düz ad onunla eşleşir.
  for (ad in c("Plan {A}", "Faz [B]", "Kod_7 *son*")) {
    gosterim <- .pk_etiket_gosterimi(ad)
    expect_match(sor(paste(ad, "projesinin bütçesi"), list(ad), paste("En pahalı proje", gosterim), gosterim), ad, fixed = TRUE)
  }
})
