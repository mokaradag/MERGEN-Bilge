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
  list(
    list(type = "user", content = .takip_onceki_soru),
    list(type = "ai", content = cevap),
    list(type = "user", content = soru)
  )
}

.takip_cfg <- function() {
  pk_select_normalize_config(list(
    timeout_sec = 20L, recall_n = 4L, min_confidence = 50L, min_margin = 15L,
    disagree_penalty = 0L, desc_chars = 220L, sample_chars = 120L, sample_n = 2L,
    history_turns = 2L, name_chars = 120L, keyword_chars = 160L, history_chars = 240L,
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
  }
  as.character(jsonlite::toJSON(govde, auto_unbox = TRUE, null = "null"))
}

.TAKIP_ADAYLAR <- "{\"candidates\":[\"q002\",\"q001\",\"q003\",\"q004\"]}"

.takip_calistir <- function(yanitlar, gecmis = .takip_gecmis(), soru = "Peki bunların bütçesi ne?",
                            oturum = NULL) {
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
  expect_lte(nchar(son$content), .takip_cfg()$history_chars)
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
    pk_select_effective_question(sonuc$secilen, "Peki bunların bütçesi ne?"), .takip_tam_soru
  )
})

test_that("kullanılamayan tam soru yok sayılır, seçim bozulmaz", {
  soru <- "Peki bunların bütçesi ne?"
  for (deger in list(NULL, "", "   ", soru, .PK_SELECT_FULL_QUESTION_SAMPLE, strrep("a", 1200L),
                     list("dizi", "değer"), 42L)) {
    sonuc <- .takip_calistir(c(.TAKIP_ADAYLAR, .takip_secim(deger)))
    expect_identical(sonuc$secilen$id, "q002")
    expect_identical(pk_select_effective_question(sonuc$secilen, soru), soru)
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
  expect_identical(pk_select_effective_question(secilen, secenek$name), .takip_tam_soru)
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
