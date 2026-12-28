# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_decide.R
# Açıklama: Faz 5 (§5.2) — DETERMİNİSTİK karar politikası ve netleştirme
#           seçenekleri (chips).
#
# Ayrıştırma `helpers_pk_query_selection_parse.R` içindedir; burada YALNIZCA
# doğrulanmış yapıdan karar üretilir. `auto` DIŞINDAKİ her durum "çalıştırma,
# sor/reddet" anlamındadır.
#
# Dosya SAFTIR: Shiny/reactive/DB/LLM/ağ bağımlılığı yoktur, worker güvenlidir.
# ==============================================================================

# Netleştirmede kullanıcıya gösterilen azami seçenek. §5.2: "Render the top 3
# as clickable chips."
.PK_SELECT_CHIP_LIMIT <- 3L

#' Netleştirme seçeneklerini (chips) kur — en fazla 3 (§5.2)
#'
#' `scores` adlandırılmış listedir; sıralama ÇAĞIRAN tarafından belirlenir.
pk_select_chips <- function(ids, library_index, scores = NULL) {
  ids <- as.character(ids)
  ids <- ids[!is.na(ids) & nzchar(ids)]
  if (!length(ids)) return(list())

  ids <- utils::head(unique(ids), .PK_SELECT_CHIP_LIMIT)

  lapply(ids, function(kimlik) {
    kayit <- library_index[[kimlik]]
    list(
      id = kimlik,
      name = if (is.list(kayit)) as.character(kayit$name %||% kimlik)[1] else kimlik,
      confidence = if (is.null(scores) || is.null(scores[[kimlik]])) NA_integer_ else scores[[kimlik]]
    )
  })
}

#' Geçiş B GÜVEN SIRALAMASINDAN netleştirme seçenekleri
#'
#' Eski sıralama "seçilen, ikinci aday, sonra Geçiş A sırası" idi ve yalnızca
#' ilk ikisinin skoru vardı. `alternates` artık HER adayı kendi güveniyle
#' taşıdığı için, kullanıcıya gösterilen "ilk 3" gerçekten en yüksek güvenli
#' üç aday olabilir; Geçiş A sırasında öne düşmüş DÜŞÜK güvenli bir aday
#' üçüncü sırayı işgal etmez.
pk_select_ranked_chips <- function(pass_b, candidates_ids, library_index) {
  kimlikler <- pass_b$id
  skorlar <- list()
  skorlar[[pass_b$id]] <- pass_b$confidence

  for (alt in pass_b$alternates) {
    kimlikler <- c(kimlikler, alt$id)
    skorlar[[alt$id]] <- alt$confidence
  }

  # SABİT TİPLİ `vapply()` SKALER BEKLER: Geçiş B bir adayın `confidence` alanını `NULL` ya da çok değerli döndürdüğünde `vapply()` "values must be length 1" ile TÜM seçimi düşürüyordu. Kullanılamayan güven `0L` sayılır; aday listenin SONUNA düşer, sessizce KAYBOLMAZ.
  guvenler <- vapply(kimlikler, function(k) {
    d <- suppressWarnings(as.integer(skorlar[[k]])[1])
    if (length(d) != 1L || is.na(d)) 0L else d
  }, integer(1), USE.NAMES = FALSE)
  sira <- order(-guvenler, kimlikler, method = "radix")
  kimlikler <- kimlikler[sira]

  # Geçiş A adaylarından hâlâ eksik kalan varsa (ör. bozuk cevap yolunda)
  # sonlarına eklenir; skorsuz gösterilirler.
  kimlikler <- unique(c(kimlikler, as.character(candidates_ids)))

  pk_select_chips(kimlikler, library_index, scores = skorlar)
}

#' Karar nesnesi
.pk_select_decision <- function(status, message_tr = NA_character_, ...) {
  out <- list(
    status = status,
    query_id = NA_character_,
    confidence = NA_integer_,
    effective_confidence = NA_integer_,
    runner_up_id = NA_character_,
    runner_up_confidence = NA_integer_,
    margin = NA_integer_,
    reason = NA_character_,
    requirements = NULL,
    capability_status = "not_asserted",
    # Tanılama: reddedilen kimlik ve VARLIK->SAYIM kanonikleştirmesi.
    capability_unknown = character(0),
    capability_canonicalized = character(0),
    alternate_scores = list(),
    lexical = list(available = FALSE, rank = NA_integer_, score = NA_real_, disagrees = FALSE, excluded_by_not_for = FALSE),
    chips = list(),
    disclosures = character(0),
    message_tr = message_tr
  )
  ust <- list(...)
  if (length(ust)) out[names(ust)] <- ust
  out
}

#' DETERMİNİSTİK karar politikası (§5.2)
#'
#' Kural sırası bilinçlidir ve TESTLE KİLİTLİDİR:
#'   1. Yapılandırma geçersiz              -> config_error (otomatik seçim kapalı)
#'   2. Aday yok                           -> no_candidates
#'   3. Geçiş B ayrıştırılamadı            -> malformed
#'   4. İfade edilemeyen anlamsal ihtiyaç  -> unsupported_requirement
#'   5. Yetenek kimliği uydurulmuş         -> unknown_capability
#'   6. Doğrulayıcı çalışamadı             -> validator_error
#'   7. Yetenek yok / sorgunun `not_for`u  -> capability_missing (KARAR VERİR, ceza değil: güven ve marj kapılarına HİÇ gelinmez)
#'   8. Model eksik bilgi bildirdi         -> missing_info
#'   9. Doğrulanmış ikinci aday yok        -> no_runner_up
#'  10. Güven eşiğin altında               -> low_confidence
#'  11. Marj eşiğin altında                -> close_margin
#'  12. aksi hâlde                         -> auto
#'
#' Yetenek kapısı GÜVENDEN ÖNCE gelir (§5.2): gerekli yeteneği sunmayan bir
#' sorguya %95 güvenle işaret eden model yine de o soruyu cevaplayamaz ve bu
#' SQL'den ÖNCE kanıtlanmalıdır.
#'
#' Sözlüksel uyuşmazlık KARAR VERMEZ; yalnızca güveni `disagree_penalty` kadar
#' düşürür ve sonuç eşiklerden geçmezse karar zaten aşağıdaki kurallarla ASKIYA
#' alınır.
pk_select_decide <- function(pass_b, candidates_ids, library_index, cfg,
                             lexical = NULL, capability_ids = NULL) {
  bos_lex <- list(available = FALSE, rank = NA_integer_, score = NA_real_, disagrees = FALSE, excluded_by_not_for = FALSE)  # `excluded_by_not_for` `pk_retrieval_agreement()` sozlesmesinin BESINCI alanidir; `bos_lex` icinde de ACIKCA tasinir, aksi halde tuketiciye `NULL` giderdi.
  if (!is.list(lexical)) lexical <- bos_lex

  if (!isTRUE(cfg$valid)) {
    return(.pk_select_decision(
      PK_SELECT_STATUS_CONFIG_ERROR,
      message_tr = paste0(
        "Sorgu seçimi yapılandırması geçersiz olduğu için otomatik seçim ",
        "devre dışı bırakıldı. Operatöre bildirin: ",
        paste(cfg$errors, collapse = " ")
      ),
      lexical = lexical
    ))
  }

  if (!length(candidates_ids)) {
    return(.pk_select_decision(
      PK_SELECT_STATUS_NO_CANDIDATES,
      message_tr = paste0(
        "Sorunuza karşılık gelen bir analiz sorgusu bulunamadı. Lütfen sorunuzu ",
        "farklı kelimelerle yeniden ifade edin."
      ),
      lexical = lexical
    ))
  }

  if (!is.list(pass_b) || !isTRUE(pass_b$ok)) {
    hata <- if (is.list(pass_b)) pass_b$error else NA_character_
    return(.pk_select_decision(
      PK_SELECT_STATUS_MALFORMED,
      message_tr = paste0(
        "Sorgu seçimi güvenilir bir sonuç üretemedi. Lütfen sorunuzu biraz daha ",
        "açık yazarak tekrar deneyin."
      ),
      chips = pk_select_chips(candidates_ids, library_index),
      disclosures = if (is.na(hata %||% NA_character_)) character(0) else as.character(hata),
      lexical = lexical
    ))
  }

  secilen <- library_index[[pass_b$id]]

  # §9 önceliği metadata -> ortam -> options -> varsayılandır. Seçim eşikleri
  # aday belli olmadan çözülemez; SEÇİM YAPILDIKTAN SONRA sorgunun kendi
  # (daha katı) politikası uygulanır.
  cfg <- pk_select_config_for_query(cfg, if (is.list(secilen)) secilen$meta else NULL)
  if (!isTRUE(cfg$valid)) {
    return(.pk_select_decision(
      PK_SELECT_STATUS_CONFIG_ERROR,
      message_tr = paste0(
        "Seçilen sorgunun seçim politikası geçersiz olduğu için analiz ",
        "çalıştırılmadı. Operatöre bildirin: ", paste(cfg$errors, collapse = " ")
      ),
      lexical = lexical
    ))
  }

  # ETKİN İZİNLİ LİSTE: aşağıdaki temizlik kararı kayıt defterinin GERÇEKTEN
  # yüklü olup olmadığına bakar; `NULL` parametre doğrulayıcının içinde çözülür.
  izinli <- capability_ids
  if (is.null(izinli)) izinli <- pk_select_capability_ids(NULL)

  dogrulama <- pk_select_validate_requirements(secilen, pass_b$requirements, capability_ids)

  # UYDURULMUŞ KİMLİK SORGU HAKKINDA KANIT DEĞİLDİR: kayıt defterinde hiç
  # bulunmayan bir kimlik (üretimde `dimension.project`) model sözleşme
  # ihlalidir, sorgunun yeterliliği hakkında bir şey söylemez. Onarım denemesi
  # `pk_select_run_pass_b()` içinde zaten harcanmıştır; doğrulanamayan kimlikler
  # düşürülür ve KALAN iddialar normal kapıdan geçer.
  dusurulen_yetenekler <- character(0)
  if (identical(dogrulama$status, "unknown_capability") &&
      exists("pk_select_drop_unknown_requirements", mode = "function", inherits = TRUE)) {
    temizlenmis <- pk_select_drop_unknown_requirements(
      pass_b$requirements, dogrulama$unknown
    )
    # KAYIT DEFTERİ YÜKLÜ DEĞİLSE TEMİZLİK HİÇ UYGULANMAZ: izinli liste boşken
    # TÜM kimlikler bilinmeyen görünür ve düşürme, iddiayı (varlık kalsa bile)
    # kanıtsız bir `auto`ya çevirirdi. Kayıt defteri YÜKLÜYKEN geriye en az bir
    # doğrulanabilir iddia kalması yeterlidir. Kısmi dağıtımda kapalı
    # başarısızlık KORUNUR.
    if (length(izinli) > 0L && !is.null(temizlenmis) &&
        !pk_select_requirements_empty(temizlenmis)) {
      yeniden <- pk_select_validate_requirements(secilen, temizlenmis, capability_ids)
      if (!identical(yeniden$status, "unknown_capability")) {
        dusurulen_yetenekler <- as.character(dogrulama$unknown %||% character(0))
        # SAKLANAN NESNE DE TEMİZLENİR: Derin Düşünme ve rakip filtresi bu
        # nesneyi yeniden doğrular; uydurulmuş kimlik kalırsa geçerli
        # alternatiflerin TAMAMI `unknown_capability` ile elenirdi.
        pass_b$requirements <- temizlenmis
        yeniden$unknown <- dogrulama$unknown
        yeniden$errors <- c(
          sprintf(paste0("Doğrulanamayan (kayıt defterinde bulunmayan) yetenek ",
                         "kimlikleri yok sayıldı: %s"),
                  paste(dusurulen_yetenekler, collapse = ", ")),
          yeniden$errors %||% character(0)
        )
        dogrulama <- yeniden
      }
    }
  }

  cipler <- pk_select_ranked_chips(pass_b, candidates_ids, library_index)

  ortak <- list(
    query_id = pass_b$id,
    confidence = pass_b$confidence,
    reason = pass_b$reason,
    requirements = pass_b$requirements,
    capability_status = dogrulama$status,
    capability_unknown = dogrulama$unknown %||% character(0),
    capability_canonicalized = dogrulama$canonicalized %||% character(0),
    alternate_scores = .pk_select_alternate_scores(pass_b),
    lexical = lexical
  )

  # Doğrulanamayan iddia, kapı GEÇİLSE bile yanıtın kaynak bölümünde bildirilir.
  kapasite_uyarisi <- character(0)
  if (length(dusurulen_yetenekler)) {
    kapasite_uyarisi <- c(kapasite_uyarisi, sprintf(
      paste0("Sorgu seçimi tanımlı olmayan yetenek kimliği bildirdi ve bu iddia ",
             "yok sayıldı: %s."),
      paste(dusurulen_yetenekler, collapse = ", ")
    ))
  }
  if (identical(dogrulama$status, "capability_missing")) {
    kapasite_uyarisi <- c(kapasite_uyarisi, sprintf(
      paste0("Seçilen analiz şu anlamsal iddiayı metadata'sında beyan etmiyor: ",
             "%s. İddia doğrulanamadı; sonucu bu bilgiyle değerlendirin."),
      paste(as.character(dogrulama$missing %||% character(0)), collapse = ", ")
    ))
  }

  # DIŞLANAN SORGU ÇİPLERDEN ANLAMSAL KAPIDAN ÖNCE ÇIKARILIR (PR #719 incelemesi, P2): filtreleme eskiden yalnızca aşağıdaki `not_for` dalındaydı, ama `.pk_select_semantic_gate()` ONDAN ÖNCE çalışır ve her erken dönüşünde `cipler` listesini OLDUĞU GİBİ yayımlar. `missing_info` dönüşünde saklanan gereksinimler onayı geçebildiği için kullanıcı, metadata'nın UYGUN DEĞİL işaretlediği sorguyu çipe basarak çalıştırabiliyordu; `pk_select_confirmed_decision()` `not_for` denetimini YENİDEN yapmaz.
  if (isTRUE(lexical$excluded_by_not_for)) cipler <- Filter(function(cip) !identical(as.character(cip$id %||% "")[1], as.character(pass_b$id %||% "")[1]), cipler %||% list())

  eksikler <- pk_select_need_policy(pass_b, cfg$min_confidence)
  kapasite_uyarisi <- c(kapasite_uyarisi, eksikler$notes)
  erken <- .pk_select_semantic_gate(pass_b, dogrulama, cipler, ortak, kapasite_uyarisi, eksikler$blocks)
  if (!is.null(erken)) return(erken)

  # `not_for` DIŞLAMASI BÜTÜN diğer kurallardan ÖNCE gelir: kapı eskiden ikinci-aday kuralından SONRA duruyordu; Geçiş B tek aday bildirdiğinde `no_runner_up` erken dönüyor ve REDDEDİLEN sorgu çip olarak GERİ TEKLİF ediliyordu. Onay yolu yalnızca saklanan gereksinimleri doğrular, `not_for`u YENİDEN değerlendirmez; kullanıcı o çipe basarak metadata'nın uygunsuz işaretlediği sorguyu çalıştırabiliyordu. `aciklamalar` bu noktada henüz tanımlı değildir; ret metni zaten kendi gerekçesini taşır.
  if (isTRUE(lexical$excluded_by_not_for)) {
    return(do.call(.pk_select_decision, c(
      list(PK_SELECT_STATUS_CAPABILITY_MISSING, message_tr = paste0(
        "Seçilen analizin tanımı bu tür bir soru için UYGUN OLMADIĞINI açıkça ",
        "belirtiyor; yanlış bir sonuç üretmemek adına analiz çalıştırılmadı. ",
        "Lütfen aşağıdaki seçeneklerden birini belirtin ya da sorunuzu netleştirin."
      ), chips = cipler, disclosures = kapasite_uyarisi),
      ortak
    )))
  }

  # --- İkinci aday: marj kapısının ÖN KOŞULU (§5.2) -------------------------
  #
  # Marj kapısı "iki analiz de akla yatkın" durumunu yakalamak içindir. İDDİA
  # EDİLEN anlamsalları KARŞILAYAMAYAN bir aday akla yatkın DEĞİLDİR: planlanan
  # işçilik sorusunda, o yeteneği hiç sunmayan bir kalan-işçilik sorgusu yakın
  # skorla "rakip" sayılıp geçerli bir seçimi `close_margin` ile durduruyordu.
  rakipler <- .pk_select_capable_alternates(pass_b, library_index, capability_ids)

  if (!length(pass_b$alternates %||% list())) {
    return(do.call(.pk_select_decision, c(
      list(
        PK_SELECT_STATUS_NO_RUNNER_UP,
        message_tr = paste0(
          "Sorgu seçimi yalnızca tek bir aday üretebildi; ikinci adayın güveni ",
          "olmadan seçimin güvenilirliği ölçülemedi. Lütfen aşağıdaki ",
          "seçeneklerden birini belirtin ya da sorunuzu netleştirin."
        ),
        chips = cipler, disclosures = kapasite_uyarisi
      ),
      ortak
    )))
  }

  ikinci <- if (length(rakipler)) rakipler[[1]] else NULL
  if (!is.null(ikinci)) {
    ortak$runner_up_id <- ikinci$id
    ortak$runner_up_confidence <- ikinci$confidence
  }

  # --- Sözlüksel uyuşmazlık: güveni ZAYIFLATIR, karar vermez ---------------
  etkin <- secilen_guven <- max(0L, suppressWarnings(as.integer(c(pass_b$confidence, 0L)[1])), na.rm = TRUE)  # SEÇİLEN ADAYIN GÜVENİ DE SKALERE İNDİRGENİR (chips yolu satır 55-58 ile AYNI kural): ham `NULL`/`NA`/çok değerli bir `confidence`, aşağıdaki eşik karşılaştırmasında `if (logical(0))` ya da `if (NA)` fırlatıp `pk_select_decide()` çağrısını çağıranın `tryCatch`i içinde düşürüyor ve kullanıcı tipli reddetme yerine iç seçim hatası görüyordu.
  aciklamalar <- kapasite_uyarisi
  if (isTRUE(lexical$disagrees)) {
    ceza <- max(0L, as.integer(cfg$disagree_penalty))
    etkin <- max(0L, etkin - ceza)
    # `DISAGREE_PENALTY = 0` "sinyali yok say" değil, "skoru etkileme ama RAPORLA" demektir; açıklama cezadan BAĞIMSIZ eklenir.
    # SIRA BİLİNMİYORSA "NA. sıra" YAZILMAZ: `pk_retrieval_agreement()` seçilen sorgu KENDİ `not_for` kaydıyla dışlandığında `rank = NA_integer_` döndürür.
    sira_var <- length(lexical$rank) == 1L && !is.na(lexical$rank)
    aciklamalar <- c(aciklamalar, if (sira_var) {
      sprintf("Sözlüksel getirim bu sorguyu %d. sırada gördü; güven %d -> %d.", as.integer(lexical$rank), secilen_guven, etkin)
    } else {
      sprintf("Sözlüksel getirim bu sorguyu aday listesinde GÖRMEDİ (kütüphane kaydı bu soruyu dışlıyor); güven %d -> %d.", secilen_guven, etkin)
    })
  }
  ortak$confidence <- secilen_guven; ortak$effective_confidence <- etkin  # `confidence` alanı da normalleştirilmiş skaleri taşır.

  # Hiçbir rakip iddiayı karşılayamıyorsa BELİRSİZLİK YOKTUR: seçilen sorgu
  # metadata'ya göre TEK yetkin adaydır. Bu durumda reddetmek, iyi tanımlanmış
  # istekleri cezalandıran bir yanlış alarm olurdu. Güven kapısı YİNE uygulanır.
  # RAKİP GÜVENİ SKALERE İNDİRGENİR: `NULL` bir `confidence` ile `etkin - ikinci$confidence` `numeric(0)` üretiyor, `marj` `integer(0)` oluyor ve marj kapısındaki `if (!is.na(integer(0)) && ...)` "argument is of length zero" fırlatıyordu; kapı, kullanıcıdan netleştirme istemek yerine iç hataya düşüyordu.
  ikinci_guven <- if (is.null(ikinci)) NA_integer_ else {
    d <- suppressWarnings(as.integer(ikinci$confidence)[1])
    if (length(d) != 1L) NA_integer_ else d
  }
  marj <- if (is.null(ikinci) || is.na(ikinci_guven)) NA_integer_ else as.integer(etkin - ikinci_guven)
  ortak$margin <- marj
  if (is.null(ikinci)) {
    aciklamalar <- c(aciklamalar, paste0(
      "Diğer adayların hiçbiri sorunun gerektirdiği anlamsal yetenekleri ",
      "sunmuyor; marj kapısı uygulanmadı."
    ))
  } else if (is.na(ikinci_guven)) {
    # RAKİP GÜVENİ OKUNAMAZSA MARJ KAPISI FAIL-OPEN OLMAZ (PR #705 inceleme, P2).
    #
    # `marj` burada `NA` olduğu için aşağıdaki `!is.na(marj)` kapısı HİÇ
    # ateşlenmiyor ve gerçek bir yakın eşleşme sessizce `auto` olarak
    # çalışıyordu; üstelik `is.null(ikinci)` dalına da girmediği için kullanıcıya
    # tek bir açıklama bile gitmiyordu. Çip yolu (`.pk_select_chip_*`) aynı
    # okunamayan değeri zaten temkinli biçimde `0L` sayar.
    aciklamalar <- c(aciklamalar, paste0(
      "İkinci adayın güven değeri okunamadı; marj kapısı kapalı başarısız oldu."
    ))
    return(do.call(.pk_select_decision, c(
      list(
        PK_SELECT_STATUS_CLOSE_MARGIN,
        message_tr = paste0(
          "Sorgu seçiminin güven karşılaştırması yapılamadı. Yanlış bir analiz ",
          "çalıştırmamak için hangisini istediğinizi belirtmenizi rica ederiz."
        ),
        chips = cipler, disclosures = aciklamalar
      ),
      ortak
    )))
  }

  if (etkin < cfg$min_confidence) {
    return(do.call(.pk_select_decision, c(
      list(
        PK_SELECT_STATUS_LOW_CONFIDENCE,
        message_tr = paste0(
          "Sorunuza hangi analizin cevap vereceğinden yeterince emin olunamadı. ",
          "Yanlış bir analiz çalıştırmamak için aşağıdaki seçeneklerden birini ",
          "belirtmenizi ya da sorunuzu netleştirmenizi rica ederiz."
        ),
        chips = cipler, disclosures = aciklamalar
      ),
      ortak
    )))
  }

  if (!is.na(marj) && marj < cfg$min_margin) {
    return(do.call(.pk_select_decision, c(
      list(
        PK_SELECT_STATUS_CLOSE_MARGIN,
        message_tr = paste0(
          "Sorunuza birden fazla analiz benzer ölçüde uygun görünüyor. Yanlış ",
          "olanı çalıştırmamak için hangisini istediğinizi belirtmenizi rica ederiz."
        ),
        chips = cipler, disclosures = aciklamalar
      ),
      ortak
    )))
  }

  do.call(.pk_select_decision, c(
    list(
      PK_SELECT_STATUS_AUTO,
      message_tr = NA_character_,
      chips = list(), disclosures = aciklamalar
    ),
    ortak
  ))
}

#' Tüm alternatif güvenlerini adlandırılmış liste olarak sakla
#'
#' Tanılama tablosu eskiden yalnızca seçilen ve ilk ikinci adayı yazıyordu;
#' üçüncü aday geçerli bir skora sahipken tabloda 0 görünüyor ve v1 uyumlu
#' telemetri "model skor vermedi" diyordu.
.pk_select_alternate_scores <- function(pass_b) {
  skorlar <- list()
  for (alt in pass_b$alternates %||% list()) skorlar[[alt$id]] <- alt$confidence
  skorlar
}

#' Anlamsal kapılar (uydurma kimlik / doğrulayıcı çökmesi / eksik yetenek /
#' ifade edilemeyen ihtiyaç / eksik bilgi)
.pk_select_semantic_gate <- function(pass_b, dogrulama, cipler, ortak,
                                     base_disclosures = character(0), need_blocks = TRUE) {
  # ERKEN ÇIKIŞTA DA BİLDİRİLİR: düşürülen uydurma kimlik açıklaması yalnızca
  # kapı geçildiğinde ekleniyor, ret metinlerinde kayboluyordu.
  karar <- function(status, mesaj, aciklamalar = character(0)) {
    do.call(.pk_select_decision, c(
      list(status, message_tr = mesaj, chips = cipler,
           disclosures = c(base_disclosures, aciklamalar)),
      ortak
    ))
  }

  # Eksik ihtiyaç/bilgi yalnızca politika durdurursa RET olur (bkz. ..._policy.R).
  ifade_edilemeyen <- pk_select_unsupported_needs(pass_b$requirements)
  if (need_blocks && length(ifade_edilemeyen)) {
    return(karar(
      PK_SELECT_STATUS_UNSUPPORTED_REQ,
      paste0(
        "Sorunuzun gerektirdiği bazı bilgiler tanımlı analiz yetenekleriyle ",
        "ifade edilemedi; yanlış bir sonuç üretmemek için analiz çalıştırılmadı."
      ),
      sprintf("Karşılanamayan ihtiyaç: %s", paste(ifade_edilemeyen, collapse = ", "))
    ))
  }

  if (identical(dogrulama$status, "unknown_capability")) {
    return(karar(
      PK_SELECT_STATUS_UNKNOWN_CAPABILITY,
      paste0(
        "Sorgu seçimi tanımlı olmayan bir anlamsal yetenek belirtti; analiz ",
        "güvenli biçimde sürdürülemedi. Lütfen sorunuzu farklı ifade edin."
      ),
      dogrulama$errors
    ))
  }

  # Doğrulayıcı çalışamadıysa KAPALI başarısız olunur. Durum `capability_missing`
  # ile BİRLEŞTİRİLMEZ: telemetri/arayüz "metadata eksik" derken gerçek kusur
  # yüklemede/kurulumda kalıyordu.
  if (identical(dogrulama$status, "validator_error")) {
    return(karar(
      PK_SELECT_STATUS_VALIDATOR_ERROR,
      paste0(
        "Sorgu seçiminin anlamsal doğrulaması yapılamadığı için analiz ",
        "çalıştırılmadı. Bu bir yapılandırma/kurulum sorunudur; operatöre ",
        "bildirin."
      ),
      dogrulama$errors
    ))
  }

  # BEYANIN YOKLUĞU, YETENEĞİN YOKLUĞUNUN KANITI DEĞİLDİR: `capability` küratörü
  # gerçek kütüphanede kaçınılmaz biçimde KISMİDİR. Varsayılan davranış tavsiye
  # kipidir (bkz. `pk_capability_match_required()`).
  if (identical(dogrulama$status, "capability_missing") &&
      isTRUE(tryCatch(pk_capability_match_required(), error = function(e) TRUE))) {
    return(karar(
      PK_SELECT_STATUS_CAPABILITY_MISSING,
      paste0(
        "Sorunuzun gerektirdiği ölçü/tarih/boyut bilgisi seçilebilecek ",
        "sorgularda tanımlı değil; yanlış bir sonuç üretmemek için analiz ",
        "çalıştırılmadı."
      ),
      dogrulama$errors
    ))
  }

  # ALAN HİÇ YOKSA `is.na(NULL)` `logical(0)` DÖNER: `if (logical(0))` "argument is of length zero" fırlatır ve istek tipli reddetme yerine iç seçim hatasına dönerdi.
  eksik_bilgi <- pass_b$missing_info
  if (need_blocks && length(eksik_bilgi) == 1L && !is.na(eksik_bilgi)) {
    return(karar(
      PK_SELECT_STATUS_MISSING_INFO,
      sprintf("Sorunuzu cevaplamak için ek bilgi gerekiyor: %s", eksik_bilgi)
    ))
  }

  NULL
}

#' İDDİA EDİLEN anlamsalları KARŞILAYABİLEN alternatifler (azalan güven)
#'
#' İddia beyan edilmemişse hiçbir aday elenmez ve liste olduğu gibi döner.
.pk_select_capable_alternates <- function(pass_b, library_index, capability_ids) {
  # SIRALAMA HER İKİ YOLDA DA UYGULANIR: iddia beyan edilmediğinde liste MODEL
  # sırasıyla dönüyor ve marj güçsüz bir adaya karşı ölçülüyordu.
  alternatifler <- .pk_select_sort_by_confidence(pass_b$alternates %||% list())
  if (!length(alternatifler)) return(list())
  if (pk_select_requirements_empty(pass_b$requirements)) return(alternatifler)

  # ASİMETRİ BİLİNÇLİDİR (inceleme, P2 reddedildi): tavsiye kipini buraya da
  # taşımak, iddiayı karşılayamayan bir adayı yeniden "rakip" sayar ve geçerli
  # seçimleri `close_margin` ile durdurur. İki kural da AYNI yöne bakar:
  # cevaplamaya. Kanıtsız rakip elenir, seçilen sorgu ise engellenmez.
  yetkin <- list()
  for (alt in alternatifler) {
    aday <- library_index[[alt$id]]
    if (is.null(aday)) next

    kontrol <- pk_select_validate_requirements(aday, pass_b$requirements, capability_ids)
    if (kontrol$status %in% c("ok", "not_asserted")) {
      yetkin[[length(yetkin) + 1L]] <- alt
    }
  }
  .pk_select_sort_by_confidence(yetkin)
}

# MARJ KAPISI EN GÜÇLÜ YETKİN RAKİBE KARŞI ÖLÇÜLÜR (azalan güven; sonlu olmayan güven en sona düşer).
.pk_select_sort_by_confidence <- function(adaylar) {
  if (!is.list(adaylar) || length(adaylar) < 2L) return(adaylar)
  puanlar <- vapply(adaylar, function(alt) suppressWarnings(as.numeric(alt$confidence)[1]), numeric(1))
  puanlar[!is.finite(puanlar)] <- -Inf
  adaylar[order(-puanlar, method = "radix")]
}
