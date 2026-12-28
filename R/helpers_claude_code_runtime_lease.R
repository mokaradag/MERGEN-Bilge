# ==============================================================================
# Dosya Yolu: R/helpers_claude_code_runtime_lease.R
# Açıklama: Bilge Yolaç aktif çalışma "lease" dosyasının yaşam döngüsü:
#           bırakma (idempotent temizlik) ve heartbeat (uzun süren
#           çalıştırmalarda çalışma alanının yetim sayılıp silinmesini önler).
#           R/helpers_claude_code_run_lifecycle.R dosyasından AYRILDI; o dosya
#           küresel 24 fonksiyon tavanındaydı ve bakım oranı bütçesini
#           tüketiyordu. Manifestte run_lifecycle'dan ÖNCE yüklenir.
# ==============================================================================

# Kilit dizinleri runtime adaylarının KARDEŞİ olan bu klasörde tutulur; temizlik
# döngüsü bu adı aday listesinden çıkarır.
CC_RUNTIME_LOCK_DIR_NAME <- ".cc-locks"

#' Bir çalışma alanının aktif çalışma lease dosyasını bırak
#'
#' Terminal yolların aynı idempotent temizliği paylaşmasını sağlar. Boş veya
#' daha önce kaldırılmış lease yolları başarıyla bırakılmış kabul edilir.
cc_release_runtime_lease <- function(runtime_lease = NULL, tekrar = TRUE) {
  lease <- try(as.character(runtime_lease %||% "")[1], silent = TRUE)
  if (inherits(lease, "try-error") || is.na(lease) || !nzchar(lease)) {
    return(invisible(FALSE))
  }

  for (deneme in 1:3) {
    silindi <- try(unlink(lease, force = TRUE, expand = FALSE), silent = TRUE)
    if (!inherits(silindi, "try-error") && !isTRUE(file.exists(lease))) {
      return(invisible(TRUE))
    }
  }

  # Terminalde silme başarısızsa aynı dizinde atomik olarak emekliye ayır.
  # Taşıma da reddedilirse etkin kira kanıtını değiştirmeden koru.
  if (isTRUE(fs::file_info(lease, follow = FALSE, fail = FALSE)$type == "file")) {
    gecici <- tempfile(pattern = basename(lease), tmpdir = dirname(lease), fileext = ".tmp")
    if (isTRUE(suppressWarnings(file.rename(lease, gecici)))) {
      try(unlink(gecici, force = TRUE, expand = FALSE), silent = TRUE)
    }
  }

  if (!file.exists(lease)) return(invisible(TRUE))
  # İşçi değil, yalnız sonlandırmayı üstlenen sunucu yeniden deneyebilir.
  if (tekrar && exists("cc_release_rejected_handoff", mode = "function")) {
    root <- dirname(dirname(lease))
    uid <- sub("^user_", "", basename(dirname(root)))
    if (cc_runtime_handoff_eligible(root, uid) && !cc_path_is_reparse_link(lease)) {
      id <- .cc_read_runtime_lease(cc_runtime_owner_file(root))
      kayit <- .cc_read_runtime_lease(lease)
      if (length(id) == 1L && identical(lease, cc_runtime_request_lease(root, id)) &&
          paste0("server=", Sys.getpid()) %in% kayit)
        return(cc_release_rejected_handoff(root, uid, id, kayit = kayit))
    }
  }
  invisible(FALSE)
}

# Kira içeriği yerinde kesilmez: geçici dosyaya yazılıp mevcut kiranın yerine
# fs/libuv ile atomik değiştirilir. Geçici paylaşım ihlali verebildiği için
# beklemeden sınırlı yeniden denenir; başarısızlıkta eski kira olduğu gibi kalır.
# Heartbeat başarısızlığı sonraki poll turunda yeniden denenir.
.cc_write_runtime_lease <- function(lease, lines) {
  tmp <- paste0(lease, ".", Sys.getpid(), ".tmp")
  on.exit(unlink(tmp, force = TRUE), add = TRUE)
  if (inherits(try(writeLines(lines, tmp, useBytes = TRUE), silent = TRUE), "try-error")) {
    unlink(tmp, force = TRUE)
    return(FALSE)
  }
  for (deneme in 1:5) {
    if (!inherits(try(fs::file_move(tmp, lease), silent = TRUE), "try-error")) return(TRUE)
  }
  unlink(tmp, force = TRUE)
  FALSE
}

# Okuma hatası NULL döner: boş kira ile okunamayan kira ayrılır, sahiplik
# satırları okunamadıysa kira yeniden yazılmaz.
.cc_read_runtime_lease <- function(lease) {
  lines <- suppressWarnings(try(readLines(lease, warn = FALSE), silent = TRUE))
  if (inherits(lines, "try-error")) NULL else lines
}

# Bilinmeyen PID yazılmaz: `pid=NA` kirayı hiçbir zaman ölü kanıtlanamaz yapardı.
cc_bind_runtime_lease <- function(lease, process = NULL, preparing = FALSE, summary = FALSE) {
  if (!nzchar(lease %||% "")) return(invisible(FALSE))
  previous <- if (file.exists(lease)) .cc_read_runtime_lease(lease) else character()
  if (is.null(previous)) return(invisible(FALSE))
  pids <- c(Sys.getpid(), if (!is.null(process)) tryCatch(process$get_pid(), error = function(e) NA_integer_))
  pids <- suppressWarnings(as.integer(pids))
  pids <- pids[!is.na(pids) & pids > 0L]
  invisible(.cc_write_runtime_lease(lease, unique(c(previous[!grepl("^(pid=NA$|worker=)", previous)],
    # Özet kuyruğundan yayıma kadar sunucu işin etkin tutucusudur.
    if (preparing || summary) paste0("worker=", Sys.getpid()),
    if (!preparing) paste0("server=", Sys.getpid()),
    paste0("host=", Sys.info()[["nodename"]]), paste0("pid=", pids)))))
}

# Kira geri kazanılabilir mi? Ortak sahip kuralı:
#  - canlı çalıştırma süreci (CLI/hazırlık çocuğu): asla; belirsiz çocuk yeniden
#    kullanılan çalışma alanına erişmemelidir
#  - yalnız uzun ömürlü sunucu süreci canlı (bu süreç ya da işçinin ebeveyni):
#    tazeleme yetim eşiği boyunca kesildiyse terk edilmiş sayılır
#  - tüm süreçler kanıtlı ölü: kısa devir penceresi yeter
#  - uzak, okunamayan veya çelişkili kira: asla
cc_runtime_lease_reclaimable <- function(lease, stale_sec = 60,
                                          orphan_sec = cc_runtime_limit("runtime_lease_orphan_sec", 86400)) {
  mtime <- tryCatch(file.info(lease)$mtime[1], error = function(e) NA)
  if (length(mtime) != 1L || is.na(mtime)) return(FALSE)
  age <- as.numeric(difftime(Sys.time(), mtime, units = "secs"))
  lines <- .cc_read_runtime_lease(lease) %||% character()
  host <- sub("^host=", "", lines[startsWith(lines, "host=")])
  kimlikler <- lines[startsWith(lines, "pid=")]
  if (any(!grepl("^pid=[1-9][0-9]*$", kimlikler))) return(FALSE)
  pids <- suppressWarnings(as.integer(sub("^pid=", "", kimlikler)))
  if (anyNA(pids) || any(pids <= 0L)) return(FALSE)
  orphan_sec <- suppressWarnings(as.numeric(orphan_sec)[1])
  if (!length(orphan_sec) || !is.finite(orphan_sec) || orphan_sec <= 0) orphan_sec <- Inf
  yetim <- is.finite(age) && age > orphan_sec
  if (length(host) != 1L || !nzchar(host) || !length(pids) ||
      any(!grepl("^(host|pid|server|worker)=", lines))) return(FALSE)
  roller <- lines[startsWith(lines, "server=") | startsWith(lines, "worker=")]
  if (!all(sub("^[^=]+=", "pid=", roller) %in% kimlikler)) return(FALSE)
  durum <- vapply(pids, function(pid) {
    v <- mergen_pid_status(pid, host, since = mtime)
    if (isTRUE(v)) 1L else if (identical(v, FALSE)) 0L else NA_integer_
  }, integer(1))
  sunucu <- suppressWarnings(as.integer(sub("^server=", "", lines[startsWith(lines, "server=")])))
  if (!length(sunucu))
    sunucu <- c(Sys.getpid(), tryCatch(ps::ps_ppid(ps::ps_handle()), error = function(e) NA_integer_))
  # Hazırlık veya özet işini tutan canlı süreç boşta sunucu sayılamaz.
  worker <- suppressWarnings(as.integer(sub("^worker=", "", lines[startsWith(lines, "worker=")])))
  worker <- worker[!is.na(worker)]
  if (any(pids %in% worker & durum %in% 1L)) return(FALSE)
  if (any(durum %in% 1L & !pids %in% sunucu)) return(FALSE)
  if (anyNA(durum)) return(FALSE)
  if (any(durum %in% 1L)) return(yetim)
  is.finite(age) && age > stale_sec
}

# Kira dizini okunamıyorsa "kira yok" sayılmaz: okunabilir dizin her zaman
# "." girdisini listeler; listelenemeyen mevcut dizin yabancı kira kabul edilir.
cc_runtime_has_foreign_lease <- function(runtime_dir, request_id, devral = FALSE) {
  metadata <- file.path(runtime_dir, "metadata")
  if (!isTRUE(dir.exists(metadata))) return(FALSE)
  girdiler <- tryCatch(list.files(metadata, all.files = TRUE, no.. = FALSE),
                       error = function(e) character())
  if (!"." %in% girdiler || any(grepl("[.]lease[.]rds$", girdiler))) return(TRUE)
  leases <- file.path(metadata, grep("^active-run-.*\\.lease$", girdiler, value = TRUE))
  own <- paste0("active-run-", gsub("[^A-Za-z0-9_.-]", "_", request_id), ".lease")
  if (nzchar(request_id)) leases <- leases[basename(leases) != own]
  if (!length(leases)) return(FALSE)
  if (length(leases) != 1L || !isTRUE(fs::file_info(leases, follow = FALSE, fail = FALSE)$type == "file") ||
      !cc_runtime_lease_reclaimable(leases, orphan_sec = Inf)) return(TRUE)
  # Listeleme ve devir aynı sahiplik kanıtını ister. Yalnız kilitli devir yazar.
  owner <- cc_runtime_owner_file(runtime_dir)
  if (!isTRUE(fs::file_info(owner, follow = FALSE, fail = FALSE)$type == "file")) return(TRUE)
  sahip <- .cc_read_runtime_lease(owner)
  if (length(sahip) != 1L || is.na(sahip) || !nzchar(sahip) ||
      basename(leases) != paste0("active-run-", gsub("[^A-Za-z0-9_.-]", "_", sahip), ".lease")) return(TRUE)
  if (!devral) return(FALSE)
  if (!cc_runtime_cleanup_lock_heartbeat()) return(TRUE)
  unlink(leases, expand = FALSE) != 0L || file.exists(leases)
}

#' Aktif çalışma lease dosyasının mtime değerini tazele (heartbeat)
#'
#' Uzun süren bir CLI çalıştırmasında lease hiç tazelenmezse temizlik yolu onu
#' yetim sayıp aktif çalışma alanını silebiliyordu.
#'
#' `Sys.setFileTime()` bazı UNC/ağ paylaşımlarında sessizce BAŞARISIZ olur ve
#' poll döngüsü dönüş değerini denetlemiyordu; lease mtime'ı yetim eşiğini aşınca
#' AKTİF çalışma alanı silinebiliyordu. Başarısızlıkta dosya YENİDEN YAZILIR
#' (yazma mtime'ı yan etki olarak günceller); o da başarısızsa uyarı yazılır.
cc_touch_runtime_lease <- function(runtime_lease = NULL) {
  lease <- try(as.character(runtime_lease %||% "")[1], silent = TRUE)
  if (inherits(lease, "try-error") || is.na(lease) || !nzchar(lease) ||
      !isTRUE(file.exists(lease))) {
    return(invisible(FALSE))
  }

  sonuc <- try(Sys.setFileTime(lease, Sys.time()), silent = TRUE)
  if (!inherits(sonuc, "try-error") && isTRUE(sonuc)) return(invisible(TRUE))

  satirlar <- .cc_read_runtime_lease(lease)
  yazildi <- length(satirlar) > 0L && .cc_write_runtime_lease(lease, satirlar)
  if (!isTRUE(yazildi)) {
    if (exists("cc_log_warn", mode = "function", inherits = TRUE)) {
      try(cc_log_warn(paste("[RUNTIME_LEASE] heartbeat yazılamadı:", basename(lease))),
          silent = TRUE)
    }
    return(invisible(FALSE))
  }

  invisible(TRUE)
}

#' Bir runtime çalışma alanının temizlik/lease kilidi dizini
#'
#' Kilit, çalışma alanının KENDİSİNİN dışında (`.cc-locks` kardeş klasöründe)
#' tutulur: aday dizinin silinmesi kilidi de yok etmemelidir.
cc_runtime_cleanup_lock_dir <- function(runtime_dir) {
  yol <- as.character(runtime_dir %||% "")[1]
  if (is.na(yol) || !nzchar(yol)) return("")
  file.path(dirname(yol), CC_RUNTIME_LOCK_DIR_NAME, paste0(basename(yol), ".lock"))
}

# Kilit tutulurken uzun süren yıkıcı adımların kirayı tazelemesi için kayıt yeri
# (R/config_file_store_index_lock.R içindeki aynı desen).
.CC_RUNTIME_LOCK_STATE <- new.env(parent = emptyenv())

#' Temizlik kilidinin kirasını tazele ve SAHİPLİĞİ bildir
#'
#' Kritik bölüm içinden çağrılır. Dönüş `FALSE` YALNIZCA kilit tutuluyorken
#' sahipliğin kaybedildiği kanıtlandığında verilir; kilit tutulmuyorsa
#' kaybedilecek sahiplik de yoktur ve `TRUE` döner. Çağıran bu değeri
#' DENETLEMELİDİR: sahiplik kaybından sonra yıkıcı işleme devam etmek, kilidi
#' devralan çalıştırmanın yeni `metadata/` dizinini ve aktif lease'ini silebilir.
cc_runtime_cleanup_lock_heartbeat <- function() {
  fn <- .CC_RUNTIME_LOCK_STATE$heartbeat
  if (!is.function(fn)) return(invisible(TRUE))
  sonuc <- try(fn(), silent = TRUE)
  if (inherits(sonuc, "try-error")) return(invisible(FALSE))
  invisible(isTRUE(sonuc))
}

# Günlük bir yetki belgesi değildir. Yalnız bu isteğin kaydettiği tek yol
# kabul edilir. Çalışma dizininden gelen bir R nesnesini geri yüklemeyiz.
cc_runtime_journal_matches <- function(root, sahip, adlar) {
  gunlukler <- grep("[.]lease[.]rds$", adlar, value = TRUE)
  if (!length(gunlukler)) return(TRUE)
  kira <- cc_runtime_request_lease(root, sahip)
  gunluk <- paste0(kira, ".rds")
  if (!identical(gunlukler, basename(gunluk)) ||
      !identical(basename(root), .cc_runtime_workdir_token(sahip)) ||
      !isTRUE(fs::file_info(gunluk, follow = FALSE, fail = FALSE)$type == "file") ||
      cc_path_is_reparse_link(gunluk)) return(FALSE)
  # saveRDS hem sıkıştırılmış dosyaya hem açık ikili bağlantıya yazabilir.
  bag <- gzfile(gunluk, "rb")
  on.exit(close(bag))
  beklenen <- serialize(kira, NULL)
  kayit <- readBin(bag, raw(), n = length(beklenen) + 1L)
  if (identical(kayit, beklenen)) return(TRUE)
  if (.Platform$OS.type != "windows") return(FALSE)
  # dirname() ayraçları dönüştürebilir. İlk kayıtta ana sürecin kökü kullanılır.
  ilk <- file.path(cc_runtime_base_dir(), basename(dirname(root)), basename(root))
  identical(kayit, serialize(cc_runtime_request_lease(ilk, sahip), NULL)) ||
    identical(kayit, serialize(chartr("\\", "/", kira), NULL))
}

#' Bir dizini ADIM ADIM sil; her adımda kira tazelenir ve sahiplik doğrulanır
#'
#' Tek bir `unlink(recursive = TRUE)` çağrısı büyük/yavaş bir UNC çalışma alanında
#' 60 saniyelik bayatlık eşiğini aşabiliyor; bu kritik bölümde tazeleme
#' olmadığından hazırlık akışı kilidi kırıp AYNI çalışma alanında yeni bir
#' `metadata/` dizini ve aktif lease oluşturabiliyordu. Süren silme bu yeni
#' girdileri de silip çalıştırmayı EKSİK bir çalışma alanıyla başlatıyordu.
#' Sahiplik kaybedilirse yıkıcı işlem DURDURULUR ve `FALSE` döner.
cc_runtime_unlink_stepwise <- function(dizin, derinlik = 32L, sahip = NULL, yetim = NULL) {
  yol <- as.character(dizin %||% "")[1]
  windows <- .Platform$OS.type == "windows"
  if ((windows && is.null(sahip)) || is.na(yol) || !nzchar(yol) || derinlik < 1L ||
      !isTRUE(cc_runtime_cleanup_lock_heartbeat())) return(invisible(FALSE))
  # Bağlantı veya belirsiz tür üzerinden alt yola inilmez. Derinlik sınırı
  # dolduğunda kalan ağacı topluca silmek de güvenli değildir.
  ilk <- fs::file_info(yol, follow = FALSE, fail = FALSE)
  tur <- ilk$type
  if (is.na(tur) || tur != "directory" || (windows && cc_path_is_reparse_link(yol))) return(invisible(FALSE))
  # libuv dizin girdisinde tüm reparse türlerini bağlantı sayar. Tek başına
  # lstat bilinmeyen reparse türünü normal dosya olarak bildirebilir.
  if (windows) {
    # libuv adları UTF-8 verir. dir_ls() işaretsiz baytları CP1254 sanıp
    # yeniden kodlamadan önce dir_map() ile al ve kodlamayı açıkça belirt.
    normal_adlar <- function(ust, tur) {
      yollar <- as.character(fs::dir_map(ust, identity, all = TRUE, type = tur))
      Encoding(yollar) <- "UTF-8"
      basename(yollar)
    }
  }
  if (windows && derinlik == 32L) {
    if (numeric_version(getNamespaceVersion("fs")) < "1.6.5") return(invisible(FALSE))
    metadata <- file.path(yol, "metadata")
    for (kok in c(dirname(dirname(yol)), dirname(yol), yol, metadata)) {
      if (!basename(kok) %in% normal_adlar(dirname(kok), "directory"))
        return(invisible(FALSE))
    }
    # Veri silinmeden önce sahiplik ve kira dosyaları da doğrulanmalıdır.
    kanit <- list.files(metadata, all.files = TRUE, pattern = "^(runtime-owner|active-run-.*[.]lease([.]rds)?)$")
    dosyalar <- normal_adlar(metadata, "file")
    if (!"runtime-owner" %in% kanit || !all(kanit %in% dosyalar)) return(invisible(FALSE))
  }
  adlar <- list.files(yol, all.files = TRUE)
  if (!"." %in% adlar) return(invisible(FALSE))
  adlar <- setdiff(adlar, c(".", ".."))
  if (windows) {
    if (!setequal(adlar, normal_adlar(yol, c("file", "directory")))) return(invisible(FALSE))
  }
  # Önce veri, sonra kira, en son sahiplik. Yarım kalan veri yeniden sınanabilir.
  sira <- if (derinlik == 32L) order(adlar == "metadata") else
    order(adlar == "runtime-owner", grepl("^active-run-.*[.]lease$", adlar))
  cocuklar <- if (length(adlar)) file.path(yol, adlar[sira])
  if (derinlik == 32L && !is.null(sahip) &&
      !identical(.cc_read_runtime_lease(cc_runtime_owner_file(yol)), sahip)) return(invisible(FALSE))
  for (cocuk in cocuklar) {
    if (!isTRUE(cc_runtime_cleanup_lock_heartbeat())) return(invisible(FALSE))
    bilgi <- fs::file_info(cocuk, follow = FALSE, fail = FALSE)
    tur <- bilgi$type
    if (is.na(tur) || (windows && cc_path_is_reparse_link(cocuk))) return(invisible(FALSE))
    if (!windows && !is.null(sahip) && tur == "symlink") {
      # Üst dizin değiştiyse aynı adlı başka bir girdiye dokunma.
      simdi <- fs::file_info(yol, follow = FALSE, fail = FALSE)
      if (!isTRUE(simdi$type == "directory" && simdi$device_id == ilk$device_id && simdi$inode == ilk$inode) ||
          !isTRUE(fs::file_info(cocuk, follow = FALSE, fail = FALSE)$type == "symlink") ||
          !isTRUE(suppressWarnings(file.remove(cocuk)))) return(invisible(FALSE))
    } else if (tur == "directory") {
      if (!isTRUE(cc_runtime_unlink_stepwise(cocuk, derinlik - 1L, sahip))) return(invisible(FALSE))
    } else {
      # Salt okunur özniteliği yalnız tek bağlantılı sıradan dosyada kaldır.
      zorla <- windows && isTRUE(bilgi$hard_links == 1)
      if (tur != "file" || unlink(cocuk, force = zorla, expand = FALSE) != 0L) return(invisible(FALSE))
    }
  }
  if (!isTRUE(cc_runtime_cleanup_lock_heartbeat()) ||
      !setequal(list.files(yol, all.files = TRUE), c(".", "..")) ||
      (windows && cc_path_is_reparse_link(yol))) return(invisible(FALSE))
  # Windows file.remove boş dizini kaldıramaz. Yalnız boşluğu doğrulanan dizin kalır.
  silindi <- if (windows) unlink(yol, recursive = TRUE, expand = FALSE) == 0L && !dir.exists(yol) else
    isTRUE(suppressWarnings(file.remove(yol)))
  if (silindi || derinlik != 32L || is.null(sahip)) return(invisible(silindi))
  # Yalnız aynı boş kök ve hâlâ elde tutulan kilit için kanıtı geri koy.
  son <- fs::file_info(yol, follow = FALSE, fail = FALSE)
  if (!isTRUE(son$type == "directory" && son$device_id == ilk$device_id && son$inode == ilk$inode) ||
      cc_path_is_reparse_link(yol) || cc_path_is_reparse_link(dirname(yol)) ||
      cc_path_is_reparse_link(dirname(dirname(yol))) ||
      !setequal(list.files(yol, all.files = TRUE), c(".", "..")) ||
      !cc_runtime_cleanup_lock_heartbeat()) return(invisible(FALSE))
  metadata <- file.path(yol, "metadata")
  if (dir.create(metadata, showWarnings = FALSE) && !cc_path_is_reparse_link(metadata)) {
    yaz <- function(ad, veri) {
      bag <- file(ad, open = "wx")
      on.exit(close(bag))
      writeLines(veri, bag, useBytes = TRUE)
    }
    yaz(cc_runtime_owner_file(yol), sahip)
    if (length(yetim)) yaz(cc_runtime_request_lease(yol, sahip), yetim)
  }
  invisible(FALSE)
}

#' Temizlik/lease kritik bölümünü TEK kilit altında çalıştır
#'
#' Lease denetimi ile `unlink()` AYRI adımlar olduğunda yeni bir çalıştırma
#' aralıkta lease oluşturabiliyor ve AKTİF çalışma alanı siliniyordu (TOCTOU).
#' Lease EDİNİMİ de aynı kilidi kullanır; kilit alınamazsa ifade ÇALIŞTIRILMAZ
#' ve `fallback` döner (yıkıcı işlem HİÇ denenmez).
cc_with_runtime_cleanup_lock <- function(runtime_dir, expr, fallback = NULL,
                                         attempts = 40L) {
  lock_dir <- cc_runtime_cleanup_lock_dir(runtime_dir)
  if (!nzchar(lock_dir)) return(fallback)

  # Ana süreç ve işçiler aynı kökü paylaşır. Kilitsiz devir veya silme yapılamaz.
  if (!exists(".cc_codex_acquire_dir_lock", mode = "function", inherits = TRUE) ||
      !exists(".cc_codex_touch_dir_lock", mode = "function", inherits = TRUE) ||
      !exists(".cc_codex_reap_dir_lock", mode = "function", inherits = TRUE)) {
    return(fallback)
  }

  dir.create(dirname(lock_dir), recursive = TRUE, showWarnings = FALSE)
  jeton <- try(.cc_codex_acquire_dir_lock(lock_dir, attempts = attempts), silent = TRUE)
  if (inherits(jeton, "try-error") || !nzchar(as.character(jeton)[1])) return(fallback)

  # Uzun süren kritik bölüm kirayı tazeleyebilsin (iç içe kilit güvenliği için
  # önceki kayıt geri yüklenir).
  onceki_heartbeat <- .CC_RUNTIME_LOCK_STATE$heartbeat
  .CC_RUNTIME_LOCK_STATE$heartbeat <- function() {
    isTRUE(.cc_codex_touch_dir_lock(lock_dir, jeton))
  }
  on.exit({
    .CC_RUNTIME_LOCK_STATE$heartbeat <- onceki_heartbeat
  }, add = TRUE)

  on.exit(try(.cc_codex_reap_dir_lock(lock_dir, jeton), silent = TRUE), add = TRUE)
  force(expr)
}

#' Yetim kalmış runtime çalışma alanlarını AÇIK bir kurtarma adımıyla geri kazan
#'
#' Rutin temizlik (`cc_cleanup_stale_runtime_dirs`) lease taşıyan bir çalışma
#' alanını ASLA silmez. Çöken bir süreçten kalan lease diski kalıcı olarak
#' doldurmasın diye geri kazanım bu AYRI işlemde yapılır ve tüm tutucuların
#' bıraktığı DOĞRULANIR: hem her lease dosyası hem de çalışma alanının KENDİSİ
#' yetim eşiğinden eski olmalıdır (eşik, kilit altında yeniden okunur).
#'
#' @param user_id Kullanıcı kimliği
#' @param keep_paths Korunacak çalışma alanı yolları
#' @return Geri kazanılan çalışma alanı sayısı
cc_reclaim_orphaned_runtime_dirs <- function(user_id = NULL,
                                             keep_paths = character(0)) {
  kullanici_dizin <- cc_runtime_user_dir(user_id)
  if (!dir.exists(kullanici_dizin)) return(invisible(0L))

  esik <- suppressWarnings(as.numeric(
    cc_runtime_limit("runtime_lease_orphan_sec", 86400)
  )[1])
  # Eşik SONLU değilse geri kazanım YAPILMAZ (operatör kapatmış demektir).
  if (length(esik) != 1L || !is.finite(esik) || esik <= 0) return(invisible(0L))

  adaylar <- tryCatch(
    list.dirs(kullanici_dizin, full.names = TRUE, recursive = FALSE),
    error = function(e) character(0)
  )
  if (!length(adaylar)) return(invisible(0L))

  koru <- .cc_scan_key(vapply(
    as.character(keep_paths %||% character(0)),
    .cc_scan_norm,
    character(1),
    USE.NAMES = FALSE
  ))

  kilit_klasoru <- if (exists("CC_RUNTIME_LOCK_DIR_NAME", inherits = TRUE)) {
    CC_RUNTIME_LOCK_DIR_NAME
  } else {
    ".cc-locks"
  }

  simdi <- Sys.time()
  geri_kazanilan <- 0L

  for (aday in adaylar) {
    if (identical(basename(aday), kilit_klasoru) ||
        !isTRUE(tryCatch(cc_runtime_handoff_eligible(aday, user_id), error = function(e) FALSE))) next
    if (.cc_scan_key(.cc_scan_norm(aday)) %in% koru) next

    if (cc_path_is_reparse_link(dirname(cc_runtime_cleanup_lock_dir(aday)))) next
    ok <- tryCatch(cc_with_runtime_cleanup_lock(aday, fallback = FALSE, {
      metadata <- file.path(aday, "metadata")
      adlar <- if (cc_runtime_handoff_eligible(aday, user_id)) list.files(metadata, all.files = TRUE) else character()
      kiralar <- grep("^active-run-.*[.]lease$", adlar, value = TRUE)
      owner <- cc_runtime_owner_file(aday)
      sahip <- if (length(kiralar) == 1L && isTRUE(fs::file_info(owner, follow = FALSE)$type == "file"))
        .cc_read_runtime_lease(owner)
      if (!"." %in% adlar || length(kiralar) != 1L || length(sahip) != 1L || is.na(sahip) || !nzchar(sahip)) {
        FALSE
      } else {
        kira <- file.path(metadata, kiralar)
        yas <- as.numeric(difftime(simdi, file.info(aday)$mtime[1], units = "secs"))
        # Yaş tek başına izin değildir. Belirsiz ve canlı süreçler korunur.
        identical(kira, cc_runtime_request_lease(aday, sahip)) &&
          isTRUE(fs::file_info(kira, follow = FALSE)$type == "file") &&
          is.finite(yas) && yas >= esik &&
          cc_runtime_lease_reclaimable(kira, stale_sec = esik, orphan_sec = Inf) &&
          cc_runtime_journal_matches(aday, sahip, adlar) &&
          {
            kanit <- .cc_read_runtime_lease(kira)
            length(kanit) > 0L && cc_runtime_unlink_stepwise(aday, sahip = sahip, yetim = kanit)
          }
      }
    }), error = function(e) FALSE)

    if (isTRUE(ok)) geri_kazanilan <- geri_kazanilan + 1L
  }

  invisible(geri_kazanilan)
}

# Ortak yedek doküman destek dizininde eşzamanlı temizlik yarışını önlemek için
# istek ömrüne bağlı kira dosyası oluşturur; serbest bırakma yolunu döndürür.
cc_bind_doc_support_extract_lease <- function(destek_dizini, support_base_dir = NULL) {
  if (nzchar(as.character(support_base_dir %||% "")[1])) return(NULL)
  kira <- file.path(destek_dizini, ".active-extract.lease")
  if (isTRUE(cc_bind_runtime_lease(kira, preparing = TRUE))) kira else NULL
}
