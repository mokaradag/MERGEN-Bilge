# ==============================================================================
# Dosya Yolu: R/helpers_pk_analysis_filters_v2.R
# Açıklama: Proje ve Kaynak Analizi v2 filtre yürütücüsü.
#
#           Derleyici (helpers_pk_filter_compile.R) ve politika
#           (helpers_pk_filter_policy.R) saf katmanlardır; bu dosya ikisini
#           birleştirip v1 ile AYNI dönüş şeklini üretir. Böylece modül tarafı
#           tek bir `apply_smart_filters()` sözleşmesiyle çalışmaya devam eder.
#
#           v1'den ayrılan noktalar (tümü MERGEN_PK_ENGINE=v2 arkasında):
#             * D5 — `filter_expression` ASLA değerlendirilmez; `eval(parse())`
#                    yolu yoktur. Alan gelirse tipli bir düşürme kaydı üretilir.
#             * D12 — ölü "genel soru" muhafızı yoktur.
#             * D1/D2/D3 — derleyici üzerinden.
#             * D4 — politika üzerinden; karar öznitelik olarak taşınır.
# ==============================================================================

# Politika kararı ve köken bilgisi çağırana ÖZNİTELİK ile taşınır; dönüş tipi
# (data.frame) v1 ile birebir aynı kalır.
PK_FILTER_V2_ATTR <- "pk_filter_v2"

# Politika sonrası GERÇEKTEN yürürlükte kalan yaprakları döndürür.
# UYGULANAN FİLTRE KAYDI, AÇIK MANTIK GRUBU YAPRAKLARINI DA KAPSAR.
#
# `derleme$groups` artık grup ağacından gelen yaprakları da GERÇEK sütun
# adlarıyla taşır (bkz. `.pk_filter_tree_groups()`), bu yüzden bu fonksiyon
# tek kaynaktan okumaya devam eder ve `(Proje=A OR Proje=B) AND Yil=2024`
# isteğinde proje kısıtı da paket/telemetri/köken alt bilgisine girer.
.pk_v2_retained_leaves <- function(groups, dropped_columns = character(0)) {
  dropped_columns <- as.character(dropped_columns %||% character(0))
  kalan <- Filter(function(g) !(g$column %in% dropped_columns), groups %||% list())
  unlist(lapply(kalan, function(g) g$applied), recursive = FALSE) %||% list()
}

# Toplulaştırma belirteci — AŞAĞIDAKİ ANA YOLLA AYNI normalleştirme.
#
# İki farklı katlama kullanılırsa boş sonuçtaki `count` dalı ile dolu sonuçtaki
# `count` dalı ayrışabilir; tek yardımcıda toplanır.
.pk_v2_agg_token <- function(aggregation) {
  ham <- as.character(aggregation %||% "")[1]
  if (is.na(ham)) return("")
  if (exists("pk_ascii_token", mode = "function", inherits = TRUE)) {
    return(pk_ascii_token(ham))
  }
  chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", trimws(ham))
}

# Desteklenen toplulaştırmalar; bunun dışındaki bir değer SESSİZCE ham satır
# listesine düşmez, tipli bir red üretir.
PK_FILTER_V2_AGGREGATIONS <- c("list", "none", "count", "sum", "group_by")

# Toplanabilir ölçü sütunları. Metadata sütun tanımı YOKSA (Tier-0 / eski
# sorgu) davranış korunur ve tüm sayısal sütunlar toplanabilir sayılır; aksi
# hâlde bu değişiklik metadata'sız her sorguyu reddederdi. Metadata VARSA
# `pk_meta_aggregate_for()` tek yetkilidir ve "sum" demediği sütun toplanmaz.
.pk_v2_additive_columns <- function(query, numeric_columns) {
  numeric_columns <- as.character(numeric_columns %||% character(0))
  if (!length(numeric_columns)) return(character(0))

  meta <- if (is.list(query)) (query$meta %||% query) else NULL
  sutun_meta <- if (is.list(meta)) meta$column_meta else NULL
  if (!is.list(sutun_meta) || !length(sutun_meta)) return(numeric_columns)

  # KAPALI BAŞARISIZ: metadata kararını verecek erişimci YOKSA hiçbir sütun
  # toplanabilir SAYILMAZ. Eskiden TÜM sayısal sütunlar dönüyordu; yani
  # metadata sözleşmesi tam da uygulanamadığı anda oran/yüzde/ID sütunları da
  # toplanıyor ve uydurma bir toplam üretiliyordu.
  if (!exists("pk_meta_aggregate_for", mode = "function", inherits = TRUE)) {
    return(character(0))
  }

  Filter(function(sutun) {
    if (!(sutun %in% names(sutun_meta))) return(FALSE)
    identical(tryCatch(pk_meta_aggregate_for(query, sutun), error = function(e) "none"), "sum")
  }, numeric_columns)
}

#' Satırları koruyan v2 filtre yürütmesi
#'
#' Sayım ve gruplama sonucu, eşleşen satırların YERİNE geçip bütün ölçü
#' sütunlarını atıyordu: "bütçe durumu nedir?" sorusuna model gruplama
#' seçtiğinde cevap bütçe değil satır sayısı anlatıyordu. Kayıt sayısı ve grup
#' kırılımı analiz paketinde ZATEN hesaplandığı için satırlar korunur. Özet
#' çerçevesi üç durumda kalır: toplama, sıfır satırın sayımı ve satır tavanını
#' aşan küme. Uygulanamayan özetleme isteği durdurmaz, AÇIKÇA bildirilir.
#'
#' @return `pk_apply_smart_filters_v2()` ile aynı; karar ek olarak `focus`
#'   (soru odağı) ve satırların yerine geçtiyse `aggregation` taşır.
pk_apply_row_filters_v2 <- function(data, filter_instructions, query = NULL) {
  talimat <- if (is.list(filter_instructions)) filter_instructions else list()
  agg <- .pk_v2_agg_token(talimat$aggregation)
  duz <- talimat
  duz$aggregation <- "list"

  sonuc <- pk_apply_smart_filters_v2(data, duz, query)
  karar <- attr(sonuc, PK_FILTER_V2_ATTR, exact = TRUE)
  karar$focus <- talimat$focus
  tamamla <- function(df, karar) {
    attr(df, PK_FILTER_V2_ATTR) <- karar
    df
  }
  if (identical(karar$action, "refuse") || !nzchar(agg) || agg %in% c("list", "none")) {
    return(tamamla(sonuc, karar))
  }

  tavan_asildi <- function() {
    if (!exists("pk_row_cap_stage", mode = "function", inherits = TRUE)) return(FALSE)
    meta <- if (is.list(query)) query$meta else NULL
    identical(pk_row_cap_stage(sonuc, query_meta = meta)$status, "too_large")
  }
  gerekli <- switch(agg, sum = TRUE, count = !nrow(sonuc) || tavan_asildi(),
                    group_by = tavan_asildi(), FALSE)
  if (gerekli) {
    ozet <- pk_apply_smart_filters_v2(data, talimat, query)
    ozet_karari <- attr(ozet, PK_FILTER_V2_ATTR, exact = TRUE)
    if (!identical(ozet_karari$action, "refuse")) {
      ozet_karari$focus <- talimat$focus
      ozet_karari$aggregation <- agg
      return(tamamla(ozet, ozet_karari))
    }
  }
  if (identical(agg, "sum") || !agg %in% PK_FILTER_V2_AGGREGATIONS) {
    karar$disclosures <- c(karar$disclosures, paste(
      "İstenen toplama bu analizin sütunlarına uygulanamadı;",
      "eşleşen kayıtların tamamı incelendi."
    ))
  }
  tamamla(sonuc, karar)
}

#' v2 filtre yürütmesi
#'
#' @return v1 ile aynı şekilde bir data.frame; `attr(x, PK_FILTER_V2_ATTR)`
#'   politika kararını, ifşaları ve köken kayıtlarını taşır.
pk_apply_smart_filters_v2 <- function(data, filter_instructions, query = NULL) {
  filter_instructions <- if (is.list(filter_instructions)) filter_instructions else list()

  filters <- filter_instructions$filters %||% list()
  aggregation <- filter_instructions$aggregation
  # GRUPLAMA SÜTUNU TEK BİR KARAKTER DEĞERE İNDİRGENİR.
  #
  # `simplifyVector = FALSE` ile ayrıştırılan model çıktısında birden çok grup
  # sütunu LİSTE olarak gelir. `group_col %in% names(dt)` o zaman uzunluğu
  # birden büyük bir vektör üretir ve R 4.3+ `&&` içinde HATA fırlatır; ayrıca
  # `by =` argümanına liste geçmek data.table tarafında tanımsız davranıştır.
  group_col <- local({
    ham <- filter_instructions$group_column
    if (is.null(ham)) return(NULL)
    duz <- unlist(ham, use.names = FALSE)
    duz <- as.character(duz)
    duz <- duz[!is.na(duz) & nzchar(trimws(duz))]
    if (!length(duz)) return(NULL)
    trimws(duz[1])
  })

  sonuc_ekle <- function(df, matched_rows, karar) {
    attr(df, PK_FILTER_V2_ATTR) <- karar
    df
  }

  bos_karar <- list(
    action = "proceed", refusal_message = NULL, disclosures = character(0),
    dropped = list(), noop_columns = character(0), applied = list(),
    matched_rows = 0L, primary_column = NULL
  )

  if (nrow(data) == 0L) {
    # BOŞ SONUÇTA DA `count` OTORİTER CEVABI SIFIRDIR.
    #
    # Bu erken dönüş toplulaştırma anahtarından ÖNCE çalışıyordu; geçerli bir
    # `aggregation = "count"` isteği sıfır satır/sıfır sütunluk bir çerçeveye
    # düşüyor ve aşağı akış bunu "veri yok/kullanılamaz" diye anlatıyordu.
    # Oysa sorunun DOĞRU cevabı `Adet = 0`dır.
    bos_agg <- .pk_v2_agg_token(aggregation)

    if (identical(bos_agg, "count")) {
      aciklama <- if (length(filters) > 0) "Filtrelenen Kayıt Sayısı" else "Toplam Kayıt Sayısı"
      return(sonuc_ekle(
        data.frame(Sonuc = aciklama, Adet = 0L, stringsAsFactors = FALSE),
        0L, bos_karar
      ))
    }

    # TOPLULAŞTIRMA ANAHTARI BOŞ SONUÇTA DA DOĞRULANIR.
    #
    # Eskiden `count` dışındaki HER değer (geçerli `sum`/`group_by` ya da
    # tamamen tanınmayan bir anahtar) sıfır sütunlu bir `data.frame()` ile
    # dönüyordu: istek ne doğrulanıyor ne de beklenen biçimi taşıyordu, üstelik
    # toplulaştırmasız yol da ORİJİNAL sütun şemasını kaybediyordu. Artık
    # tanınmayan anahtar dolu sonuçtaki ile AYNI biçimde REDDEDİLİR ve
    # toplulaştırmasız boş sonuç sütun şemasını KORUR.
    if (nzchar(bos_agg) && !(bos_agg %in% PK_FILTER_V2_AGGREGATIONS)) {
      bos_red <- bos_karar
      bos_red$action <- "refuse"
      bos_red$refusal_message <- paste0(
        "\U000026A0\U0000FE0F **Analiz yapılamadı:** İstenen özetleme biçimi (`",
        as.character(aggregation)[1], "`) desteklenmiyor. Lütfen sorunuzu ",
        "sayma, toplama veya gruplama olarak yeniden ifade edin."
      )
      return(sonuc_ekle(data[0, , drop = FALSE], 0L, bos_red))
    }

    return(sonuc_ekle(data[0, , drop = FALSE], 0L, bos_karar))
  }

  # D5: filter_expression bilerek YOK SAYILIR. v1'de bu alan
  # `subset(dt, eval(parse(text = expr_str)))` ile çalıştırılıyordu; ifade
  # metni LLM üretimi olduğundan bu, prompt enjeksiyonuyla erişilebilen
  # RCE biçimli bir yoldu.
  # BOŞ DİZİ DÜŞÜRME KAYDI ÜRETMEZ.
  #
  # LLM `filter_expression: []` döndürdüğünde jsonlite bunu `list()` /
  # `character(0)` yapar; `as.character(...)[1]` `NA_character_` üretir ve
  # `nzchar(NA)` R'de TRUE'dur. Sonuç: HİÇ ifade verilmemişken kullanıcıya
  # "çalıştırılabilir ifade düşürüldü" diye bir bozulma bildiriliyordu.
  ifade_dusurmesi <- list()
  ifade <- tryCatch(as.character(filter_instructions$filter_expression),
                    error = function(e) character(0))
  ifade <- ifade[!is.na(ifade) & nzchar(trimws(ifade))]
  if (length(ifade)) {
    ifade_dusurmesi <- list(list(
      leaf = list(column = "filter_expression", values = character(0)),
      reason = "çalıştırılabilir ifade v2 motorunda kabul edilmez"
    ))
    cat("[SMART_FILTER_V2] filter_expression yok sayildi (D5: eval(parse) kaldirildi).\n")
  }

  # --- Faz 4 (§5.4): VARLIK ÇÖZÜMLEME -------------------------------------
  # Filtre planı doğrulandıktan SONRA, derlemeden ÖNCE. Bulanıklık HANGİ
  # DEĞERİN filtreleneceğini çözer, hangi satırın değil; bu yüzden derleyiciye
  # her zaman KANONİK değerler gider. Belirsiz/çözümlenemeyen bir ÖZNE analizi
  # DURDURUR: yanlış bir varlık üzerinden üretilmiş sayı, hiç yanıt
  # vermemekten daha zararlıdır.
  cozumleme <- NULL
  if (exists("pk_entity_resolve_filter_plan", mode = "function")) {
    cozumleme <- tryCatch(
      pk_entity_resolve_filter_plan(
        data = data, filters = filters, query = query,
        chat_history = filter_instructions$chat_history,
        prior_context = filter_instructions$prior_entity_context
      ),
      error = function(e) {
        # KAPALI BAŞARISIZ: çözümleyici hatası "çözümleme yokmuş gibi devam et"
        # ANLAMINA GELMEZ. Geçici bir bağımlılık/yapılandırma hatası, HANGİ
        # DEĞERİN filtreleneceğini sessizce değiştirir (kanonik değer yerine ham
        # LLM değeri) ve kullanıcı bunu göremez. Analiz durdurulur.
        cat(sprintf("[SMART_FILTER_V2] Varlik cozumleme HATASI: %s\n",
                    conditionMessage(e)))
        list(
          action = "halt",
          filters = filters,
          decisions = list(),
          disclosures = character(0),
          message_tr = paste0(
            "\U000026A0\U0000FE0F **Analiz yapılamadı:** Sorunuzdaki varlık ",
            "(proje/kişi/masraf yeri) adı doğrulanamadı. Doğrulanmamış bir ",
            "değer üzerinden üretilen sayı yanıltıcı olacağı için analiz ",
            "DURDURULDU. Lütfen tekrar deneyin."
          )
        )
      }
    )
  }

  if (!is.null(cozumleme)) {
    filters <- cozumleme$filters

    if (identical(cozumleme$action, "halt")) {
      karar <- bos_karar
      karar$action <- "refuse"
      karar$refusal_message <- cozumleme$message_tr
      karar$disclosures <- cozumleme$disclosures
      karar$entity_decisions <- cozumleme$decisions
      karar$matched_rows <- 0L
      return(sonuc_ekle(data[0, , drop = FALSE], 0L, karar))
    }
  }

  derleme <- pk_filter_compile(data, filters, query = query)
  politika <- pk_filter_zero_match_policy(data, filters, derleme, query)

  # Sıfır eşleşme nedeniyle DÜŞÜRÜLEN ikincil sütunlar da köken kaydına girer;
  # böylece Faz 0'ın gözlem hattı bunları kullanıcıya görünen alt bilgide
  # "düşürülen filtre" uyarısı olarak yayımlar.
  sifir_dusurmeleri <- list()
  if (identical(politika$action, "dropped_secondary")) {
    # NEDEN SÜTUNA GÖRE SEÇİLİR: `dropped_columns` iki farklı nedeni birleştirir.
    # Sabit "hiçbir kayıtla eşleşmedi" gerekçesi, yalnızca aynı mantık grubunda
    # olduğu için çıkarılan sütunlar hakkında YANLIŞ bilgi veriyor ve politika
    # katmanının ürettiği ifşa metniyle çelişiyordu.
    yan_hasar_sutunlari <- as.character(politika$group_collateral_columns %||% character(0))
    sifir_dusurmeleri <- lapply(politika$dropped_columns, function(sutun) {
      list(
        leaf = list(column = sutun, values = character(0)),
        reason = if (sutun %in% yan_hasar_sutunlari) {
          "aynı mantık grubunda yer aldığı için uygulanmadı"
        } else {
          "hiçbir kayıtla eşleşmediği için uygulanmadı"
        }
      )
    })
  }

  dusenler <- c(derleme$dropped, ifade_dusurmesi, sifir_dusurmeleri)

  karar <- list(
    action = politika$action,
    refusal_message = politika$refusal_message,
    disclosures = c(
      politika$disclosures,
      if (is.null(cozumleme)) character(0) else cozumleme$disclosures
    ),
    entity_decisions = if (is.null(cozumleme)) list() else cozumleme$decisions,
    dropped = dusenler,
    dropped_columns = politika$dropped_columns,
    noop_columns = derleme$noop_columns,
    primary_column = politika$primary_column,
    # RAPORLANAN FİLTRELER = POLİTİKADAN SONRA GERÇEKTEN KALANLAR.
    #
    # Eskiden burada derleyicinin uyguladığı TÜM yapraklar bildiriliyordu;
    # oysa sıfır eşleşme politikası bir kısmını sonradan DÜŞÜRÜP maskeyi
    # yeniden derliyor. Köken alt bilgisi/telemetri bu yüzden uygulanmamış bir
    # filtreyi uygulanmış gibi gösterebiliyordu.
    applied = .pk_v2_retained_leaves(derleme$groups, politika$dropped_columns),
    groups = derleme$groups
  )

  if (identical(politika$action, "refuse")) {
    karar$matched_rows <- 0L
    return(sonuc_ekle(data[0, , drop = FALSE], 0L, karar))
  }

  maske <- politika$mask
  if (is.null(maske)) maske <- rep(TRUE, nrow(data))
  filtrelenmis <- data[maske, , drop = FALSE]
  eslesen <- nrow(filtrelenmis)
  karar$matched_rows <- eslesen

  cat(sprintf(
    "[SMART_FILTER_V2] Filtre grubu: %d | eslesen satir: %d / %d\n",
    length(derleme$groups), eslesen, nrow(data)
  ))

  # BOŞ DEĞER "TOPLULAŞTIRMA YOK" DEMEKTİR; tanınmayan biçim DEĞİLDİR.
  #
  # Ayrıştırıcı `simplifyVector = FALSE` kullandığı için model `"aggregation": []`
  # ya da `""` döndürdüğünde değer BOŞ LİSTE/BOŞ DİZE olarak gelir. Eski kapı
  # yalnızca `NULL` denetliyordu: boş değer enum denetimine düşüp isteğin
  # TAMAMINI "İstenen özetleme biçimi (`NA`) desteklenmiyor" ile reddediyordu.
  # Doğru davranış, alanın hiç gelmemesiyle AYNI: toplulaştırmasız satır listesi.
  if (!is.null(aggregation) && nzchar(.pk_v2_agg_token(aggregation))) {
    # Yerelden bağımsız ASCII küçük harf: Türkçe Windows'ta `tolower()` "I"yı
    # noktasız `ı` yapar ve büyük harfle gelen bir toplulaştırma adı sessizce
    # tanınmaz hâle gelir.
    agg <- .pk_v2_agg_token(aggregation)

    reddet <- function(mesaj) {
      karar$action <- "refuse"
      karar$refusal_message <- mesaj
      karar$matched_rows <- 0L
      sonuc_ekle(data[0, , drop = FALSE], 0L, karar)
    }

    # BİLİNMEYEN TOPLULAŞTIRMA SESSİZCE HAM SATIRA DÜŞMEZ.
    #
    # Eskiden tanınmayan bir `aggregation` değeri (ya da eksik/geçersiz
    # `group_column`) hiçbir dala girmiyor ve fonksiyon filtrelenmiş HAM
    # satırları döndürüyordu. Kullanıcı "departman bazında topla" derken
    # binlerce satırlık ham liste alıyor, üstelik bunu istediği özet sanıyordu.
    if (!(agg %in% PK_FILTER_V2_AGGREGATIONS)) {
      return(reddet(paste0(
        "\U000026A0\U0000FE0F **Analiz yapılamadı:** İstenen özetleme biçimi (`",
        as.character(aggregation)[1], "`) desteklenmiyor. Lütfen sorunuzu ",
        "sayma, toplama veya gruplama olarak yeniden ifade edin."
      )))
    }

    if (identical(agg, "count")) {
      aciklama <- if (length(filters) > 0) "Filtrelenen Kayıt Sayısı" else "Toplam Kayıt Sayısı"
      return(sonuc_ekle(
        data.frame(Sonuc = aciklama, Adet = eslesen, stringsAsFactors = FALSE),
        eslesen, karar
      ))
    }

    if (identical(agg, "sum")) {
      # TOPLAMA YALNIZCA METADATA'NIN TOPLANABİLİR (additive) İLAN ETTİĞİ
      # ÖLÇÜLERE UYGULANIR.
      #
      # Eskiden her sayısal sütun toplanıyordu; oran, yüzde, birim fiyat,
      # stok/anlık bakiye ve ID benzeri sütunlar da dâhil. Bunların toplamı
      # ANLAMSIZDIR ve model bu sayıyı gerçek bir ölçü gibi aktarır.
      sayisal <- names(filtrelenmis)[vapply(filtrelenmis, is.numeric, logical(1))]
      toplanabilir <- .pk_v2_additive_columns(query, sayisal)

      if (!length(toplanabilir)) {
        return(reddet(paste0(
          "\U000026A0\U0000FE0F **Toplama yapılamadı:** Bu sorgunun sonucunda ",
          "toplanabilir (additive) olarak tanımlanmış bir ölçü sütunu yok. ",
          "Oran/yüzde/birim değer gibi sütunların toplamı yanıltıcı olacağı ",
          "için toplama YAPILMADI. Sayma veya gruplama deneyebilirsiniz."
        )))
      }

      # HİÇ SONLU GÖZLEM YOKKEN SIFIR ÜRETİLMEZ.
      #
      # `sum(x, na.rm = TRUE)` tamamı `NA` olan bir sütun için 0 döner ve bu
      # çerçeve aşağı akışta GÖZLENMİŞ bir toplam gibi kullanılır; kullanıcı
      # gerçek bir sıfır görür. Paket istatistiği sözleşmesi (`PK_FACT_NO_FINITE`)
      # sonlu gözlemi olmayan ölçüyü KULLANILAMAZ sayar; bu yol da aynı
      # sözleşmeye uyar ve `NA` bildirir.
      #
      # `integer64` SÜTUNU `as.numeric()` İLE ÇEVRİLMEZ.
      #
      # `bit64::integer64` bir double içinde saklanır; `is.numeric()` TRUE
      # döner, bu yüzden sütun buraya kadar gelir. Ama `as.numeric()` 2^53
      # üstündeki her değeri en yakın temsil edilebilir double'a YUVARLAR
      # (`9007199254740993` -> `9007199254740992`) ve toplam SESSİZCE yanlış
      # çıkar. `integer64` tipinde `Inf`/`NaN` yoktur; geçerlilik ölçütü
      # yalnızca `is.na()`'dır ve `sum()` bit64'ün kendi yöntemine dağıtılarak
      # kesinliği korur.
      toplamlar <- lapply(toplanabilir, function(nc) {
        sut <- filtrelenmis[[nc]]
        if (inherits(sut, "integer64")) {
          gecerli <- sut[!is.na(sut)]
          if (!length(gecerli)) return(NA_real_)
          return(sum(gecerli))
        }
        ham <- suppressWarnings(as.numeric(sut))
        sonlu <- ham[!is.na(ham) & is.finite(ham)]
        if (!length(sonlu)) return(NA_real_)
        sum(sonlu)
      })
      names(toplamlar) <- toplanabilir
      # `check.names = FALSE`: boşluklu ya da Türkçe bir ölçü adını
      # `make.names()` YENİDEN YAZAMAZ; başlık kaynak sütuna eşlenebilir kalır.
      return(sonuc_ekle(
        as.data.frame(toplamlar, stringsAsFactors = FALSE, check.names = FALSE),
        eslesen, karar
      ))
    }

    if (identical(agg, "group_by")) {
      if (is.null(group_col) || !(as.character(group_col)[1] %in% names(filtrelenmis))) {
        return(reddet(paste0(
          "\U000026A0\U0000FE0F **Gruplama yapılamadı:** Gruplanacak sütun (`",
          as.character(group_col %||% "belirtilmedi")[1],
          "`) sonuç kümesinde bulunamadı. Ham kayıt listesi döndürmek ",
          "sorduğunuz sorudan başka bir soruyu yanıtlardı."
        )))
      }
      dt <- data.table::as.data.table(filtrelenmis)
      sayimlar <- as.data.frame(dt[, .N, by = group_col])
      if (!"Adet" %in% names(sayimlar)) names(sayimlar)[ncol(sayimlar)] <- "Adet"
      return(sonuc_ekle(sayimlar, eslesen, karar))
    }
  }

  sonuc_ekle(as.data.frame(filtrelenmis), eslesen, karar)
}
