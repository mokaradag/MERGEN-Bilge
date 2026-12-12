# R/server_welcome_handlers.R
# Dosya Yolu: R/server_welcome_handlers.R
# Açıklama: Hoş geldin ekranı işlemleri için yardımcı fonksiyonlar.
# Bu dosya server.R'den ayrılarak modülerlik sağlanmıştır.
 
#' Hoş Geldin Ekranı İşleyicilerini Başlat
#' @description Hoş geldin ekranı ile ilgili fonksiyonları kurar
#' @param session Shiny session nesnesi
#' @param values Ana reaktif değerler
#' @param saved_chats_data Kayıtlı sohbetler modülü
#' @param session_files Oturum dosyaları reactiveVal
#' @param filePreview Dosya önizleme modülü
#' @param current_user_id Mevcut kullanıcı kimliği
#' @param file_manager_data Dosya yöneticisi modülü
#' @return Hoş geldin ekranı fonksiyonlarını içeren liste
welcomeHandlersInit <- function(session, values, saved_chats_data, session_files,
                                 filePreview, current_user_id, file_manager_data,
                                 user_first_name = NULL) {
								 
  resolve_user_first_name <- function() {
    deger <- if (is.function(user_first_name)) {
      tryCatch(user_first_name(), error = function(e) NULL)
    } else {
      user_first_name
    }

    deger <- as.character(
      deger %||%
        session$userData$user_first_name %||%
        session$userData$user_config$first_name %||%
        ""
    )[1]

    deger %||% ""
  }
  
  # Hoş geldin ekranını render et
  # Bu fonksiyon welcome ekranını oluşturur ve animasyonları başlatır
	render_welcome_screen <- function(saved_chats, replace_existing = FALSE) {
	  if (!isTRUE(shiny::isolate(values$show_welcome))) {
		return(invisible(NULL))
	  }

	  # Welcome ekranı zaten bağlıysa ve tam yenileme istenmiyorsa
	  # sadece Son Konuşmalar bölümünü güncelle.
	  if (isTRUE(session$userData$welcome_screen_attached) && !isTRUE(replace_existing)) {
		shinyjs::runjs("
		  $('#welcome_fullscreen_container').removeClass('hidden').show();
		  $('#chat_content_container').hide();
		")

        refresh_recent_chats(saved_chats)

		# Hafif yeniden gösterme yolunda da modern welcome animasyonlarını yeniden bağla.
		# Karakter seçimi Kişiselleştirme sayfasında gizli welcome canvas'ını etkilemiş
		# olabilir; Ana Söyleşi'ye dönünce video, neural canvas ve greeting tekrar
		# görünür DOM ölçüleriyle başlatılmalıdır. Mesajlar ANINDA gönderilir:
		# istemci tarafı (modern_welcome_handler.js) DOM hazır olana dek kendi
		# içinde yeniden dener; sunucu tarafı shinyjs::delay tur atlatması video
		# ve neural animasyonun başlamasını gereksiz geciktiriyordu.
		session$sendCustomMessage("initModernWelcome", list())
		session$sendCustomMessage("initPersonalGreeting", list(
		  first_name = resolve_user_first_name()
		))

		return(invisible(NULL))
	  }

	  # Mevcut welcome içeriğini ve chat içeriğini tamamen temizle
	  shiny::removeUI(selector = "#welcome_fullscreen_container > *", multiple = TRUE, immediate = TRUE)

	  # Animasyonları önce temizle
	  # NOT: DeepSpaceIntro'yu burada yok etme! Giriş ekranı kendi yaşam
	  # döngüsünü module_startup_screen.R ve mode_selection.js ile yönetir.
	  # Burada yok etmek, aktif giriş animasyonunu sonlandırır.
	  shinyjs::runjs("
		if(window.WelcomeVideoPlayer && window.WelcomeVideoPlayer.destroy) {
		  window.WelcomeVideoPlayer.destroy();
		}
		if(window.WelcomeNeuralNetwork && window.WelcomeNeuralNetwork.destroy) {
		  window.WelcomeNeuralNetwork.destroy();
		}
		if(window.WelcomeGreeting && window.WelcomeGreeting.destroy) {
		  window.WelcomeGreeting.destroy();
		}
		if(window.WelcomePersonalGreeting && window.WelcomePersonalGreeting.destroy) {
		  window.WelcomePersonalGreeting.destroy();
		}
	  ")

	  # Konteyneri göster ve UI ekle
	  shinyjs::runjs("
		$('#welcome_fullscreen_container').empty().removeClass('hidden').show();
		$('#chat_content_container').empty().hide();
	  ")

	  shiny::insertUI(
		selector = "#welcome_fullscreen_container",
		where = "beforeEnd",
		ui = createWelcomeScreen(saved_chats),
		immediate = TRUE
	  )

	  session$userData$welcome_screen_attached <- TRUE

		# Animasyonları başlat (yalnızca gerçek full render'da çağrılmalı).
		# insertUI(immediate=TRUE) DOM mesajı websocket'te bu mesajlardan önce
		# gider; istemci tarafı ayrıca DOM hazır olana dek kendi içinde yeniden
		# dener. Sunucu tarafı gecikme turları video/neural başlangıcını
		# geciktirdiği için kaldırıldı.
		session$sendCustomMessage("initModernWelcome", list())
		session$sendCustomMessage("initPersonalGreeting", list(
		  first_name = resolve_user_first_name()
		))

		shinyjs::delay(40, {
		  # Açılış yükleme ekranı, welcome istemci bileşenleri GERÇEKTEN hazır
		  # olmadan kapanmasın: sol arka plan videosunun OYNUYOR olması, dinamik
		  # karşılama ve Son Konuşmalar bölümünün varlığı kontrol edilir.
		  # Arka plan videoları açılışta app_loading_media.js tarafından HTTP
		  # önbelleğine tam ısıtıldığı için bgPlaying normalde ~1 sn içinde true
		  # olur. Backstop bilinçli olarak uzun tutulur (eski 3 sn yerine ~12 sn):
		  # böylece checkpoint, video gerçekten oynamadan erken/yanıltıcı biçimde
		  # gönderilmez. Açılış çubuğu stall gözcüsü ilerleme oldukça beklemeyi
		  # sürdürdüğü için bu uzun pencere erken kapanışa yol açmaz.
		  shinyjs::delay(220, {
			shinyjs::runjs("
			  (function() {
				var attempts = 0;
				var timer = setInterval(function() {
				  // Serit secici acikken karsilama boot'u bilinçli olarak
				  // ertelenmistir; sayaç ilerletilmez ve 12 sn backstop
				  // welcome_client_ready'yi ERKEN gonderemez. Kontrol, serit
				  // cozuldukten sonra kaldigi yerden devam eder.
				  if (window.MergenStartupLane &&
				      typeof window.MergenStartupLane.needsSelection === 'function' &&
				      window.MergenStartupLane.needsSelection()) {
				    return;
				  }

				  attempts += 1;

				  // Hizli Baslangic seridinde arka plan videosu bilinçli olarak
				  // oynatilmaz; hazir-olma kontrolu video kosulunu beklemez.
				  var fastLane = document.documentElement.classList.contains('mergen-fast-lane');

				  var videos = Array.prototype.slice.call(
					document.querySelectorAll('.modern-welcome-video')
				  );

				  var bgPlaying = videos.some(function(v) {
					return v.readyState >= 2 && !v.paused;
				  });

				  var greetingReady = !!document.getElementById('dynamic-greeting-text');
				  var recentReady = !!document.querySelector('.modern-welcome-footer-section');

				  if (((fastLane || bgPlaying) && greetingReady && recentReady) || attempts >= 120) {
					clearInterval(timer);
					Shiny.setInputValue('welcome_client_ready', {
					  bg_playing: bgPlaying,
					  fast_lane: fastLane,
					  greeting_ready: greetingReady,
					  recent_ready: recentReady,
					  timestamp: Date.now()
					}, { priority: 'event' });
				  }
				}, 100);
			  })();
			")
		  })
		})
	}
 
  # Geç tamamlanan kayıt yalnız görünür listenin alt bölümünü günceller.
  refresh_recent_chats <- function(saved_chats) {
    if (!isTRUE(shiny::isolate(values$show_welcome)) ||
        !isTRUE(session$userData$welcome_screen_attached)) return(invisible(NULL))
    shiny::removeUI(
      selector = "#welcome_fullscreen_container .modern-welcome-footer-section",
      session = session,
      multiple = TRUE,
      immediate = TRUE
    )

    shiny::insertUI(
      selector = "#welcome_fullscreen_container .modern-welcome-left-panel",
      session = session,
      where = "beforeEnd",
      ui = createModernRecentChatsSection(saved_chats),
      immediate = TRUE
    )
  }
  session$userData$refresh_recent_chats <- refresh_recent_chats

  # İlk çizim beklemez. İşçi hazır değilse veya sorgu reddedilirse
  # aynı oturum ve sürüm için yalnız bir kez daha dene.
  onizleme_suruyor <- FALSE
  soylesileri_yenile <- function() {
    if (onizleme_suruyor) return(invisible(NULL))
    uid <- shiny::isolate(resolve_effective_user_id(session, current_user_id))
    if (!isTRUE(uid > 0L)) return(invisible(NULL))
    sahip <- mergen_session_owner_guard(session)
    surum <- session$userData$saved_chats_yetkili_surum
    gecerli <- function() sahip() && identical(surum, session$userData$saved_chats_yetkili_surum)
    onizleme_suruyor <<- TRUE
    dene <- function(tekrar = TRUE) {
      basarisiz <- function(e = NULL) {
        if (tekrar && gecerli()) {
          later::later(function() dene(FALSE), delay = 1)
        } else {
          onizleme_suruyor <<- FALSE
          if (gecerli()) log_warn("[WELCOME] Son konuşmalar yenilenemedi.")
        }
        NULL
      }
      if (!gecerli()) return(basarisiz())
      sirali <- !mergen_startup_async_worker_ready()
      if (sirali && (tekrar || isTRUE(as.logical(Sys.getenv("MERGEN_DISABLE_FUTURES", "false")))))
        return(basarisiz())
      once <- shiny::isolate(values$saved_chats)
      is <- tryCatch(mergen_startup_chat_preview_promise(uid, 6L, session$token, gecerli, ayri_surec = sirali),
                     error = promises::promise_reject)
      promises::then(is, function(sonuc) {
        onizleme_suruyor <<- FALSE
        if (!gecerli() || !length(sonuc)) return(NULL)
        shiny::isolate({
          yeni <- mergen_saved_chats_merge_preview(sonuc, once, values$saved_chats, session)
          if (!identical(yeni, values$saved_chats)) {
            values$saved_chats <- yeni
            refresh_recent_chats(yeni)
          }
        })
        NULL
      }, onRejected = basarisiz)
      invisible(NULL)
    }
    dene()
  }

  start_new_chat <- function() {
    # Mesaj gönderimi ve kayıtlı söyleşi açılışı karşılama DOM'unu kaldırır.
    # Yalnız zaten görünürken bağlı olan ekranı yerinde güncelleyebiliriz.
    yeniden_kur <- !isTRUE(values$show_welcome)
    chat_start_new_chat(session, values, saved_chats_data, session_files,
                        filePreview, current_user_id, file_manager_data)

    # Kayıtlı Söyleşiler aynı reaktif listeyi izliyor. Özet sorgusu ve ikinci
    # bir yenileme hem bu oturumu hem aynı süreçteki diğer oturumları bekletir.
    render_welcome_screen(values$saved_chats, replace_existing = yeniden_kur)
    if (!onizleme_suruyor) session$onFlushed(soylesileri_yenile, once = TRUE)
  }

  # Fonksiyonları döndür
  list(
    render_welcome_screen = render_welcome_screen,
    start_new_chat = start_new_chat
  )
}