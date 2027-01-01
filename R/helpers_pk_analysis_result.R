# ==============================================================================
# Dosya Yolu: R/helpers_pk_analysis_result.R
# Açıklama: Proje ve Kaynak Analizi sonuç kurucusu — v1 / v2 ayrımının TEK yeri.
#
#           Bu dosya, modülün kuyruğundaki "istatistik -> yük -> sistem istemi ->
#           dönüş sözleşmesi" bloğunu üstlenir. Amaç master plan §6'nın açık
#           talebidir: `R/module_proje_kaynak_analizi.R` KÜÇÜLMELİDİR. v2 dalını
#           modülün içine yazmak modülü büyütürdü.
#
#           v1 DALI DAVRANIŞ OLARAK DEĞİŞMEZ: aynı `generate_statistical_summary()`,
#           aynı yük kurucusu, aynı sistem istemi ve aynı dönüş sözleşmesi
#           (`data = secure_data` dâhil — D21 yalnızca v2'de düzeltilir, çünkü
#           §10 motor sınırı v1 kararlarına dokunmayı yasaklar).
#
#           v2 DALI (§5.7 / §5.8 / §5.9 / §5.11):
#             * analiz paketi TÜM satırlar üzerinden kurulur,
#             * sistem istemi epistemik etiketleme kullanır ve markdown tablo
#               ÜRETMEZ,
#             * sonuç tablosu ve Excel eki R tarafından üretilir,
#             * D21: `data` artık filtre SONRASI çerçevedir.
#
#           Dosya G/Ç yapar (dışa aktarım dosyası yazımı ve oturum kapsamlı
#           sunum); saf DEĞİLDİR. Saf kararlar paket/kompozisyon/dışa aktarım
#           planı dosyalarındadır.
# ==============================================================================

.pk_result_meta <- function(query) {
  if (is.list(query) && is.list(query$meta)) return(query$meta)
  list()
}

# v1 kuyruğu: BİREBİR korunur.
.pk_result_v1 <- function(filtered_data, secure_data, query, user_prompt,
                          analysis_mode, user_filter_applied) {
  stat_summary <- generate_statistical_summary(
    filtered_data,
    max_preview_rows = if (nrow(filtered_data) <= 500) nrow(filtered_data) else 500,
    mode = analysis_mode,
    rls_total_rows = nrow(secure_data),
    user_filter_applied = user_filter_applied,
    pre_aggregated_columns = query$pre_aggregated_columns,
    # U45: kuratorlu sutun metadatasi ÖLÇÜ sozlesmesini belirler; yoksa
    # ozetleyici yalnizca yapisal kimlik dislamasi uygular.
    column_meta = .pk_result_meta(query)$column_meta
  )

  data_str <- pk_build_analysis_payload(
    stat_summary = stat_summary, query = query, engine_is_v2 = FALSE, policy = NULL
  )

  if (nrow(secure_data) > nrow(filtered_data)) {
    data_str <- paste0(
      data_str,
      # `secure_data` YETKİLENDİRME SONRASI çerçevedir; yalnızca kullanıcı
      # filtresi `filtered_data` ile eklenir. Eski metin modele bu sayının RLS
      # ÖNCESİ olduğunu söylüyordu; model yetkili alt kümeyi veritabanı geneli
      # payda gibi sunabiliyordu (aynı yükteki filtreleme uyarısıyla çelişir).
      sprintf(paste0("\n\n(Kullanici yetkisi uygulandiktan SONRA, kullanici ",
                     "filtresinden ONCE toplam %d satir vardi)"),
              nrow(secure_data))
    )
  }

  list(
    type = "data_analysis",
    data = secure_data,
    prompt_context = pk_build_analysis_system_prompt(analysis_mode, query),
    user_context = paste0(
      "KULLANICI SORUSU:\n", user_prompt,
      "\n\n--- R TARAFINDAN HAZIRLANAN ISTATISTIKSEL OZET ---\n", data_str,
      "\n\n--- OZET SONU ---\n\n",
      "Talimat: Yukaridaki istatistikleri kullanarak kullanicinin sorusuna DOGRUDAN cevap ver. ",
      "Sayilari AYNEN kullan. Trendleri ve onemli bulgulari vurgula."
    ),
    query_name = query$name,
    max_tokens = 4096
  )
}

# Modelin gördüğü "uygulanan filtre" listesi, LLM'in ÇIKARDIĞI ham küme değil
# gerçekten UYGULANAN kümedir. `apply_smart_filters()` geçersiz/etkisiz
# filtreleri düşürür; ham kümeyi göstermek pakete, `Bilgi` sayfasına ve alt
# bilgiye "bu filtre uygulandı" dedirtirdi — üstelik ifşa bloğu aynı filtrenin
# düşürüldüğünü söylerken.
.pk_result_effective_filters <- function(policy, filter_criteria) {
  if (is.list(policy) && !is.null(policy$applied) &&
      exists(".pk_filter_leaf_to_v1", mode = "function", inherits = TRUE)) {
    donusen <- tryCatch(lapply(policy$applied, .pk_filter_leaf_to_v1), error = function(e) NULL)
    if (is.list(donusen)) return(structure(donusen, nested = attr(policy$applied, "nested")))
  }
  filter_criteria$filters %||% list()
}

# Paket bütçesi, İSTEĞİN TAMAMINI kapsamalıdır: sistem istemi, kullanıcı
# sorusu, politika ifşası ve kuyruk talimatları da aynı yükün parçasıdır.
.pk_result_packet_budget <- function(overhead_chars, meta) {
  butce <- if (exists("pk_prompt_char_budget", mode = "function", inherits = TRUE)) {
    suppressWarnings(as.integer(pk_prompt_char_budget(query_meta = meta)))
  } else {
    120000L
  }
  if (length(butce) != 1L || is.na(butce) || butce <= 0L) butce <- 120000L

  # SABİT YÜK BÜTÇEYİ TÜKETİYORSA YAPAY ASGARİ AYRILMAZ.
  #
  # Eski `max(1000L, ...)` tabanı, zorunlu metin (sistem istemi + kullanıcı
  # sorusu + ifşalar + kuyruk talimatları) bütçeyi ZATEN aşmışken pakete 1000
  # karakter daha veriyordu. Sonuç, uç noktanın bağlam sınırının sessizce
  # aşılması ve isteğin TAMAMEN düşmesiydi. Negatif/ sıfır kalan bütçe artık
  # `0` olarak bildirilir; çağıran bunu `over_budget` olarak görür ve
  # deterministik özete iner.
  kalan <- as.integer(butce) - as.integer(overhead_chars)
  if (is.na(kalan) || kalan <= 0L) return(0L)
  kalan
}

# v2 kuyruğu: analiz paketi + kompozisyon + dışa aktarım.
.pk_result_v2 <- function(filtered_data, secure_data, query, user_prompt,
                          analysis_mode, policy, filter_criteria, session,
                          username = NULL, stop_check = NULL) {
  durduruldu <- function() is.function(stop_check) && isTRUE(tryCatch(stop_check(), error = function(e) FALSE))

  # Durdurma NEDENİ tiplidir: kullanıcı Stop'u ile son tarih AYRI sonuçlardır.
  halt_durumu <- function() {
    if (durduruldu()) return("cancelled")
    if (!exists("pk_async_stage_gate", mode = "function", inherits = TRUE)) return(NULL)
    jeton <- getOption("mergen.pk.async.cancel_token", NULL)
    son_tarih <- getOption("mergen.pk.async.deadline_at", NULL)
    if (is.null(jeton) && is.null(son_tarih)) return(NULL)
    kapi <- tryCatch(pk_async_stage_gate(jeton, son_tarih), error = function(e) NULL)
    if (!is.list(kapi) || !isTRUE(kapi$halt)) return(NULL)
    as.character(kapi$status %||% "cancelled")[1]
  }
  iptal_sonucu <- function(status = NULL) {
    list(type = "pk_stopped",
         pk_halt_status = as.character(status %||% halt_durumu() %||% "cancelled")[1])
  }
  meta <- .pk_result_meta(query)
  teslim <- query$pk_original_question %||% user_prompt
  if (length(policy$aggregation_error))
    return(list(type = "error_message", content = paste("İstenen özetleme uygulanamadı.", policy$aggregation_error)))
  etkin_filtreler <- .pk_result_effective_filters(policy, filter_criteria)

  # `filtered_rows` FİLTRE SONRASI POPÜLASYONDUR, ÇIKTI SATIRI DEĞİL (PR #719
  # inceleme, P2): `pk_apply_smart_filters_v2()` eşleşen çerçeveyi TEK SATIRLIK
  # bir `count` ya da N satırlık bir `group_by` özetiyle DEĞİŞTİREBİLİR ve
  # `nrow(filtered_data)` o zaman alt bilgide "3.000.000 (yetkiniz dâhilinde)
  # -> 1 (filtre sonrası)" gibi GERÇEK DIŞI bir kapsam bildiriyordu; aynı
  # sayı `pk_scope_signature()` ve köken alt bilgisine de giriyor. Politika
  # TOPLULAŞTIRMA ÖNCESİ sayımı `matched_rows` alanında taşır; telemetri tarafı
  # (`module_proje_kaynak_analizi.R`) zaten bu kuralı uyguluyordu.
  pk_filtreli_satir <- local({
    ham <- suppressWarnings(as.integer(policy$matched_rows)[1])
    if (length(ham) == 1L && !is.na(ham) && ham >= 0L) ham else nrow(filtered_data)
  })

  # PAKET KURULUMU KALAN BÜTÇEYLE SINIRLIDIR.
  #
  # `pk_packet_build()` büyük ama izinli bir sonuçta TÜM ÇERÇEVE üzerinde
  # kapsam/kategorik/gruplama/örnekleme işi yapar ve bu iş ilk iptal
  # denetiminden ÖNCE gelirdi. Sınırlı senkron geri düşmede bu, ana Shiny olay
  # döngüsünü bloke eder; işçide ise son tarih gözcüsü kullanıcıya çoktan yanıt
  # verdikten SONRA bile işçiyi meşgul tutardı. İş R/Rcpp hesabıdır, dolayısıyla
  # geçen süre bütçesi onu gerçekten kesebilir.
  if (!is.null(halt_durumu())) return(iptal_sonucu())

  if (is.data.frame(policy$summary)) filtered_data <- policy$summary
  paketi_kur <- function() {
    pk_packet_build(filtered_data, query, list(
      limitations = policy$sum_warning,
      focus = policy$focus %||% list(), aggregation = policy[["aggregation"]] %||% policy$summary_kind,
      authorized_rows = nrow(secure_data),
      filtered_rows = pk_filtreli_satir,
      filters = etkin_filtreler,
      request_periods = pk_request_period_values(query$pk_selection$intent %||% teslim),
      filter_status = filter_criteria$status,
      degradations = if (exists("pk_degradations_from_filter_status", mode = "function",
                                inherits = TRUE)) {
        pk_degradations_from_filter_status(filter_criteria$status)
      } else {
        list()
      },
      pre_aggregated_columns = query$pre_aggregated_columns
    ))
  }
  paket_sonucu <- if (exists("pk_async_bounded_fs", mode = "function", inherits = TRUE)) {
    pk_async_bounded_fs(paketi_kur, getOption("mergen.pk.async.deadline_at", NULL))
  } else {
    NULL
  }

  if (is.list(paket_sonucu)) {
    if (!isTRUE(paket_sonucu$ok)) {
      # `pk_async_bounded_fs()` HER hata için `ok = FALSE` döner; hepsini son
      # tarih saymak GERÇEK bir paket kurulum hatasını (ör. bozuk sütun
      # metadata'sı) "süre doldu" diye raporluyor, hata metnini atıyor ve hata
      # yolunu HİÇ çalıştırmıyordu. Gerçek halt (iptal/son tarih) ile iç hata
      # AYRILIR.
      durum_paket <- halt_durumu()
      butce <- if (exists("pk_deep_bounded_deadline_reason", mode = "function", inherits = TRUE)) {
        pk_deep_bounded_deadline_reason(paket_sonucu,
                                        getOption("mergen.pk.async.deadline_at", NULL))
      } else if (identical(paket_sonucu$error, "budget_exhausted")) {
        "deadline"
      } else {
        NULL
      }
      if (!is.null(durum_paket) || !is.null(butce)) {
        return(iptal_sonucu(durum_paket %||% butce %||% "deadline"))
      }
      stop(as.character(paket_sonucu$error %||% "Analiz paketi kurulamadi.")[1], call. = FALSE)
    }
    paket <- paket_sonucu$value
  } else {
    paket <- paketi_kur()
  }

  ifsa <- if (is.list(policy) &&
              exists("pk_filter_policy_disclosure_block", mode = "function", inherits = TRUE)) {
    pk_filter_policy_disclosure_block(
      policy, dropped = policy$dropped %||% list(),
      noop_columns = policy$noop_columns %||% character(0)
    )
  } else {
    NULL
  }

  sistem_istemi <- pk_build_analysis_system_prompt_v2(analysis_mode, query)
  kuyruk_talimati <- paste0(
    "\n\n--- VERI SONU ---\n\n",
    "Talimat: YALNIZCA yukaridaki verideki olgulari kullanarak cevap ver. ",
    # Tam bir ornek jeton BASILMAZ; kopyalanan uydurma kimlik `unknown_fact`
    # uretiyordu. Soz dizimi tarif edilir, jetonun kendisi verinin icindedir.
    "Sayilari KENDIN YAZMA; sayinin gecmesi gereken yere o olgunun veride ",
    "basili yuva jetonunu (`{{fact:` ile baslayan) AYNEN kopyala, degeri R ",
    "yerlestirir. Hesaplama yapma, tablo uretme. Soruyu ILK CUMLEDE cevapla; ",
    "one cikan kayitlari adlariyla an, genel istatistik dokumu yazma."
  )
  bas_talimati <- paste0("KULLANICI SORUSU:\n", user_prompt,
                         "\n\n--- R TARAFINDAN HESAPLANAN ANALIZ VERISI ---\n")

  # Bütçe muhasebesi PAKETİN DEĞİL isteğin tamamınındır.
  sabit_yuk <- nchar(sistem_istemi, type = "chars") +
    nchar(bas_talimati, type = "chars") +
    nchar(kuyruk_talimati, type = "chars") +
    nchar(as.character(ifsa %||% ""), type = "chars")

  # SON TARİH de bu kapılarda gözlenir. `durduruldu()` yalnızca kullanıcı
  # Stop'unu okur; paket kurulduktan sonra süresi dolan bir istek aksi hâlde
  # kompozisyona ve dışa aktarım işine DEVAM ederdi. Tipli durum da giriş
  # anındaki `iptal` yerine O ANKİ kapıdan alınır.
  durum <- halt_durumu()
  if (!is.null(durum)) return(iptal_sonucu(durum))

  yazi <- pk_packet_render(paket, budget = .pk_result_packet_budget(sabit_yuk, meta),
                           query_meta = meta)

  tum_olgular <- pk_packet_all_facts(paket)
  paket$warnings <- c(policy$sum_warning, paket$groups$ranking_warning,
    if (exists("pk_select_disclosures", mode = "function")) pk_select_disclosures(query))

  if (isTRUE(yazi$over_budget)) {
    # ISTEME GIDEN OZET YUVA TASIR. Kullaniciya gosterilen deterministik yedek
    # yalnizca etiket + bicimlenmis deger basar; ayni metni pakete koymak modele
    # hicbir MESRU yuva birakmiyor, gorunen degeri kopyalamaya itiyordu.
    ozet <- paste(c(
      "### BUTCE ASIMI",
      paste("- Analiz verisi yapilandirilmis bicimde istem butcesine SIGMADI;",
            "asagida yalnizca R tarafindan hesaplanan olgularin YUVALARI yer",
            "aliyor. Sayilari yine yazma; ilgili yuvayi kopyala."),
      "",
      pk_compose_facts_prompt_summary(paket$facts)
    ), collapse = "\n")

    if ((identical(paket$scope$aggregation, "group_by") || isTRUE(paket$focus$explicit_group)) && length(paket$groups$top)) {
      # Filtre ve eşleşen kayıt yuvası kırılımla birlikte kalır. Sınır tüm metne uygulanır.
      # Genel toplamlar yalnız gruplardan yer kalırsa eklenir.
      ust <- paste(.pk_render_filters(paket), "Yalnızca bütçeye sığan ilk gruplar gösteriliyor.", sep = "\n\n")
      genel <- if (identical(paket$scope$aggregation, "sum")) pk_compose_facts_prompt_summary(paket$facts)
      kisa <- paket
      for (n in rev(seq_along(paket$groups$top))) {
        kisa$groups$top <- head(paket$groups$top, n)
        # Dar özetin görünmeyen grupları tam paketin kalanlar yuvasıyla aynı değildir.
        if (n < length(paket$groups$top)) kisa$groups$other_groups <- 0L
        ozet <- paste(ust, .pk_render_groups(kisa), sep = "\n")
        if (nchar(ozet) <= yazi$budget) break
      }
      if (length(genel) && nchar(ozet) + nchar(genel) + 2L <= yazi$budget) ozet <- paste(ozet, genel, sep = "\n\n")
    }
    if (nchar(ozet, type = "chars") <= yazi$budget) {
      yazi$text <- ozet
      yazi$chars <- nchar(ozet, type = "chars")
      yazi$over_budget <- FALSE
      yazi$omitted <- c(yazi$omitted, "Paket butce nedeniyle deterministik ozete indirildi.")
    } else {
      return(list(
        type = "error_message",
        content = paste0(
          "Bu sorunun sonucu tek yanıtta özetlenemeyecek kadar geniş. Proje, ",
          "tarih aralığı ya da tek bir ölçü belirterek soruyu daraltır mısınız?"
        )
      ))
    }
  }

  karar <- pk_compose_decide(nrow(filtered_data), ncol(filtered_data), teslim, meta)

  # SON TARİH de bu kapılarda gözlenir. `durduruldu()` yalnızca kullanıcı
  # Stop'unu okur; paket kurulduktan sonra süresi dolan bir istek aksi hâlde
  # kompozisyona ve dışa aktarım işine DEVAM ederdi. Tipli durum da giriş
  # anındaki `iptal` yerine O ANKİ kapıdan alınır.
  durum <- halt_durumu()
  if (!is.null(durum)) return(iptal_sonucu(durum))

  artefakt <- NULL
  if (!identical(karar$mode, "inline_table")) {
    artefakt <- tryCatch(
      pk_export_build(
        filtered_data, paket,
        context = list(
          worker_dir = if (inherits(session, "pk_async_worker_session")) session$worker_dir,
          query_id = query$id, query_name = query$name,
          # Denetim kimliği, RLS/telemetride kullanılan KİMLİĞİ DOĞRULANMIŞ
          # kullanıcı adıdır; `user_config$name` bir görünen ad olabilir,
          # boş olabilir veya kullanıcı tarafından değiştirilebilir.
          username = as.character(username %||%
            tryCatch(session$userData$user_config$name, error = function(e) NULL) %||% "?")[1],
          filters = etkin_filtreler, rls_scope = "Kullanıcı yetkisi uygulandı",
          resolved_values = unlist(lapply(policy$entity_decisions, function(x) if (identical(x$decision, "auto")) x$values)),
          note = policy$sum_warning,
          # Dışa aktarımın `Bilgi` sayfasındaki "Filtre sonrası kayıt" alanı AYNI
          # popülasyon sayısıdır (yukarı bak).
          authorized_rows = nrow(secure_data), filtered_rows = pk_filtreli_satir
        ),
        base_name = query$id %||% "pk_analiz", query = query, format = karar$format,
        # Yazım + geri okuma DOĞRULAMASI uzun sürer; iptal jetonu oraya da
        # geçirilmezse Durdur tüm I/O bitene kadar GÖZLENEMEZDİ.
        stop_check = stop_check
      ),
      error = function(e) {
        cat("[PK_ANALIZ] Disa aktarim hatasi\n")
        list(status = "failed", files = list(),
             message = "Dışa aktarım sırasında beklenmeyen bir hata oluştu.")
      }
    )
    # İşçi dosyayı korur. Bağlantıyı sahiplik denetiminden sonra gerçek oturum kurar.
    if (!inherits(session, "pk_async_worker_session"))
      artefakt <- tryCatch(pk_export_serve(session, artefakt), error = function(e) artefakt)
  }

  # SON TARİH de bu kapılarda gözlenir. `durduruldu()` yalnızca kullanıcı
  # Stop'unu okur; paket kurulduktan sonra süresi dolan bir istek aksi hâlde
  # kompozisyona ve dışa aktarım işine DEVAM ederdi. Tipli durum da giriş
  # anındaki `iptal` yerine O ANKİ kapıdan alınır.
  #
  # ÜRETİLEN DOSYA DİSKTE BIRAKILMAZ: bu kapı artefakt KURULDUKTAN SONRA
  # çalışır ve sonucu atar. Yazım + geri okuma doğrulaması geniş sonuçlarda
  # uzun sürdüğü için Durdur/son tarih tam bu pencereye düşebilir; temizlik
  # olmadan sunulmuş XLSX/CSV oturum bitene kadar diskte kalıyor ve iptal
  # edilen her istek RLS ile filtrelenmiş yeni bir kopya biriktiriyordu.
  durum <- halt_durumu()
  if (!is.null(durum)) {
    if (is.list(artefakt) && length(artefakt$files %||% list()) &&
        exists(".pk_export_discard_files", mode = "function", inherits = TRUE)) {
      try(.pk_export_discard_files(artefakt$files), silent = TRUE)
    }
    return(iptal_sonucu(durum))
  }

  blok <- paste0(pk_compose_block(karar, filtered_data, artefakt, meta, meta,
                                  focus = policy$focus),
                 if (length(paket$groups$ranking_warning)) paste0("\n\n", paket$groups$ranking_warning),
                 pk_compose_reference_links(query))

  list(
    type = "data_analysis",
    # D21: v1 filtre ÖNCESİ çerçeveyi döndürüyordu ve hiçbir çağıran onu
    # okumuyordu. v2'de bu alan gerçekten sunulan veridir.
    data = filtered_data,
    prompt_context = sistem_istemi,
    user_context = paste0(bas_talimati, yazi$text,
                          if (is.null(ifsa)) "" else paste0("\n\n", ifsa),
                          kuyruk_talimati),
    query_name = query$name,
    max_tokens = 4096,
    # Grup kırılımındaki ve bağlam bölümlerindeki olgular da doğrulama
    # indeksine girer; aksi hâlde DOĞRU alıntılanmış bir grup toplamı
    # `unknown_fact` sayılırdı.
    pk_facts = c(tum_olgular, pk_record_name_facts(
      pk_compose_visible_names(karar, filtered_data, meta, policy$focus), "tablo", paket$scope$scope_signature)),
    pk_answer_block = blok,
    pk_attachment = artefakt,
    pk_fallback_text = pk_compose_facts_summary(paket$facts,
      attachment_available = pk_attachment_is_served(artefakt) &&
        identical(artefakt$files[[1]]$format, "xlsx"), packet = paket),
    pk_packet_chars = yazi$chars
  )
}

#' Analiz sonucunu kur (motor sınırına göre v1 veya v2)
#'
#' @param filtered_data Yetki VE kullanıcı filtresi uygulanmış çerçeve.
#' @param secure_data Yetki uygulanmış, kullanıcı filtresi UYGULANMAMIŞ çerçeve.
#' @param policy v2 filtre politikası kararı (varsa).
pk_build_analysis_result <- function(filtered_data, secure_data, query, user_prompt,
                                     filter_criteria = list(), policy = NULL,
                                     session = NULL, engine_is_v2 = FALSE,
                                     username = NULL, stop_check = NULL) {
  analysis_mode <- query$analysis_mode %||% "summary"
  kullanici_filtresi <- nrow(filtered_data) < nrow(secure_data)

  if (!isTRUE(engine_is_v2)) {
    return(.pk_result_v1(filtered_data, secure_data, query, user_prompt,
                         analysis_mode, kullanici_filtresi))
  }

  .pk_result_v2(filtered_data, secure_data, query, user_prompt, analysis_mode,
                policy, filter_criteria, session, username = username,
                stop_check = stop_check)
}
