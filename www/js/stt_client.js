// www/js/stt_client.js


// Medya tanılama logu: üretimde sessiz; localStorage.MERGEN_DEBUG_MEDIA = "1"
// ile açılır. Uyarı/hata logları (console.warn/error) her zaman açık kalır.
var mergenMediaDbg = window.__mergenMediaDbg = window.__mergenMediaDbg || function() {
  try {
    if (window.localStorage && localStorage.getItem('MERGEN_DEBUG_MEDIA') === '1' && window.console) {
      console.log.apply(console, arguments);
    }
  } catch (e) {}
};

window.STT_Client = (function() {
    let mediaRecorder = null;
    let audioContext = null;
    let stream = null;
    let animationId = null;
    let analyser = null;
    let dataArray = null;
    // Ses çubukları kabı (beş <i>); pencere yaşam döngüsünün de çapasıdır.
    let barsElement = null;
    let barItems = [];

    // UI Elements
    let timerElement = null;
    let startTime = 0;
    let timerInterval = null;
    
    // Config
    const CHUNK_INTERVAL_MS = 3000;
    // Sessizlik eşiği biraz düşürüldü: kısa/alçak sesli "merhaba" gibi ifadeler
    // eskiden istemci tarafında elenip hiç gönderilmiyordu (issue #2).
    const SILENCE_THRESHOLD = 0.02;

    function restoreMusicAfterSTT() {
        if (window.MusicManager &&
            typeof window.MusicManager.unduckAfterSTT === 'function') {
            window.MusicManager.unduckAfterSTT();
        }
    }
    
    let isRecordingActive = false;
    let chunkTimer = null;
    let restartTimer = null;
    // Bir önceki okuma, duraklatılan parça ve son kayıt aynı anda bekleyebilir.
    const okumalar = [];
    const OKUMA_SINIRI = 3;
    let eksik = false;
    let ardisikHata = 0;
    let temizlemeJetonu = null;

    let lifecycleToken = 0;

    function microphoneOff() {
        if (!barsElement) return;
        const modal = barsElement.closest('.modal');
        const status = modal?.querySelector('.stt-status');
        if (status) {
            status.textContent = 'Mikrofon kapalı';
            status.classList.remove('recording');
        }
        const button = modal?.querySelector('.btn-stt-record');
        if (button) button.disabled = true;
    }
	
    let modalCleanupElement = null;

    function setSttModalInactive() {
        try {
            if (window.Shiny && typeof window.Shiny.setInputValue === 'function') {
                window.Shiny.setInputValue('stt_modal_active', false, { priority: 'event' });
            }
        } catch (e) {}
    }

    function unbindModalHiddenCleanup() {
        if (modalCleanupElement && window.jQuery) {
            try {
                window.jQuery(modalCleanupElement).off('hidden.bs.modal.mergenSttCleanup');
            } catch (e) {}
        }
        modalCleanupElement = null;
    }

    function bindModalHiddenCleanup(nsPrefix) {
        unbindModalHiddenCleanup();

        if (!barsElement || !window.jQuery) return;

        const modal = barsElement.closest('.modal');
        if (!modal) return;

        modalCleanupElement = modal;

        window.jQuery(modal)
            .off('hidden.bs.modal.mergenSttCleanup')
            .one('hidden.bs.modal.mergenSttCleanup', function() {
                mergenMediaDbg('[STT] Modal kapanış fallback temizliği çalıştı');
                try {
                    stopAndCleanup(nsPrefix || '');
                } catch (e) {
                    console.warn('[STT] Modal kapanış temizliği başarısız:', e);
                    restoreMusicAfterSTT();
                }
                setSttModalInactive();
            });
    }
    
    // --- SES ÇUBUKLARI DURUMU ---
    const MODES = {
        IDLE: 'IDLE',
        LISTENING: 'LISTENING'
    };

    // Beş çubuk, konuşma bandındaki frekans dilimlerini izler. Hareket
    // azaltıldığında çubuklar CSS'teki sabit basamaklarda kalır.
    const BAR_COUNT = 5;
    const BAR_MIN = 0.22;
    const azHareket = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)');

    let currentMode = MODES.IDLE;
    let frameNo = 0;
    let smoothedBars = new Array(BAR_COUNT).fill(0);

	function init(config) {
		config = config || {};

		// Önceki bekleyen mikrofon isteğini ve kayıt oturumunu geçersiz kıl
		if (stream || mediaRecorder || audioContext || isRecordingActive || okumalar.length) {
			stopAndCleanup(config.nsPrefix || '');
		}
		const token = ++lifecycleToken;
        temizlemeJetonu = null;
        ardisikHata = 0;

		// STT başlatılırken müziği tamamen sessize al - mikrofon paraziti önlenir
		if (window.MusicManager) {
			window.MusicManager.duckForSTT();
		}

		const { barsId, timerId, nsPrefix } = config;
		if (!barsId) {
			restoreMusicAfterSTT();
			return;
		}

		barsElement = document.getElementById(barsId);
		timerElement = timerId ? document.getElementById(timerId) : null;

        if(!barsElement) {
            restoreMusicAfterSTT();
            return;
        }

        bindModalHiddenCleanup(nsPrefix || '');

        barItems = Array.prototype.slice.call(barsElement.querySelectorAll('i'), 0, BAR_COUNT);
        smoothedBars = new Array(BAR_COUNT).fill(0);

        // İzin beklenirken de duraklatma ve sürdürme isteğini koru.
        isRecordingActive = true;
        navigator.mediaDevices.getUserMedia({ audio: true })
            .then(audioStream => {
                if (token !== lifecycleToken || !barsElement) {
                    audioStream.getTracks().forEach(track => track.stop());
                    return;
                }

                stream = audioStream;
                stream.getAudioTracks().forEach(track => track.addEventListener('ended', () => {
                    if (token !== lifecycleToken || !stream) return;
                    // Aygıt kaybı iptal değildir. Alınmış sesleri sırayla teslim et.
                    kaydiKes(nsPrefix, 'Mikrofon bağlantısı kesildi. Metni kontrol edin.');
                }, { once: true }));
                const button = barsElement.closest('.modal')?.querySelector('.btn-stt-record');
                if (button) button.disabled = false;
                startVisualizer(stream);
                
                currentMode = isRecordingActive ? MODES.LISTENING : MODES.IDLE;
                
                startTime = Date.now();
                startTimer();
                if (isRecordingActive) kaydiBaslat(nsPrefix);
                
                // Start Animation Loop
                if (barsElement) draw();
            })
            .catch(err => {
                if (token !== lifecycleToken) return;

                console.warn("[STT] Mikrofon erişimi başlatılamadı:", err);
                stopAndCleanup(nsPrefix);
                alert("Mikrofona erişilemedi. Lütfen tarayıcı izinlerini kontrol edin.");
            });
    }
    
	function startVisualizer(stream) {
	  if (!audioContext) {
		audioContext = new (window.AudioContext || window.webkitAudioContext)();
	  }
	  analyser = audioContext.createAnalyser();
	  analyser.fftSize = 256;
	  analyser.smoothingTimeConstant = 0.85;

	  const source = audioContext.createMediaStreamSource(stream);
	  source.connect(analyser);
	  dataArray = new Uint8Array(analyser.frequencyBinCount);
	  // Not: Müzik zaten init() içinde duckForSTT() ile sessize alındı
	}
    
    // Ölçüm döngüsü: sessizlik eşiği için segment RMS'ini izler ve çubukları
    // günceller. Çizim yoktur; yalnız beş çubuğun dikey ölçeği değişir.
    function draw() {
        if (!barsElement) return;
        animationId = requestAnimationFrame(draw);

        let bands = null;
        if (analyser) {
            analyser.getByteFrequencyData(dataArray);

            let sum = 0;
            for (let i = 0; i < dataArray.length; i++) sum += dataArray[i] * dataArray[i];
            const rms = Math.sqrt(sum / dataArray.length);

            if (isRecordingActive && mediaRecorder) {
                const an = Date.now();
                if (an - mediaRecorder.sonOlcum > 200) mediaRecorder.kesinti = true;
                if (mediaRecorder.maxRMS != null) mediaRecorder.olculdu = true;
                mediaRecorder.sonOlcum = an;
                mediaRecorder.maxRMS = Math.max(mediaRecorder.maxRMS ?? 0, rms / 128.0);
            }

            // Konuşma bandı (yaklaşık ilk 40 kutu) beş dilime bölünür.
            bands = [];
            const bandWidth = 8;
            for (let b = 0; b < BAR_COUNT; b++) {
                let bandSum = 0;
                for (let k = 0; k < bandWidth; k++) bandSum += dataArray[2 + b * bandWidth + k] || 0;
                bands.push(bandSum / bandWidth / 255);
            }
        }

        // Hareket azaltıldığında ya da her ikinci karede DOM'a yazılmaz.
        frameNo++;
        if (barItems.length === 0 || (frameNo % 2) !== 0) return;
        if ((azHareket && azHareket.matches) || !document.body.classList.contains('animations-enabled')) {
            if (barItems[0].style.transform) barItems.forEach(function (bar) { bar.style.removeProperty('transform'); });
            return;
        }

        const dinliyor = currentMode === MODES.LISTENING;
        for (let b = 0; b < barItems.length; b++) {
            const target = (dinliyor && bands) ? Math.min(1, bands[b] * 1.6) : 0;
            smoothedBars[b] += (target - smoothedBars[b]) * 0.35;
            const olcek = BAR_MIN + (1 - BAR_MIN) * smoothedBars[b];
            barItems[b].style.transform = 'scaleY(' + olcek.toFixed(3) + ')';
        }
    }

    function startTimer() {
        if (timerInterval) clearInterval(timerInterval);
        timerInterval = setInterval(() => {
            if (!isRecordingActive) return;
            const diff = Math.floor((Date.now() - startTime) / 1000);
            const m = Math.floor(diff / 60).toString().padStart(2, '0');
            const s = (diff % 60).toString().padStart(2, '0');
            if (timerElement) timerElement.innerText = `${m}:${s}`;
        }, 1000);
    }
    
    function kaydiKes(nsPrefix, uyari) {
        eksik = true;
        stopRecording(nsPrefix);
        microphoneOff();
        stream.getTracks().forEach(t => t.stop());
        stream = null;
        window.showToast?.(uyari, 'warning');
        if (!mediaRecorder && !okumalar.length) stopAndCleanup(nsPrefix);
    }

    function kaydiBaslat(nsPrefix) {
        if (!isRecordingActive || !stream || mediaRecorder) return;
        if (okumalar.length >= OKUMA_SINIRI) {
            const durum = barsElement?.closest('.modal')?.querySelector('.stt-status');
            if (durum) durum.textContent = 'Ses işleniyor';
            return;
        }
        try {
            startRecordingLoop(stream, nsPrefix);
        } catch {
            if (mediaRecorder?.state === 'inactive') mediaRecorder = null;
            kaydiKes(nsPrefix, 'Ses kaydı başlatılamadı. Metni kontrol edin.');
        }
    }

    function siraylaGonder(nsPrefix) {
        while (okumalar.length && okumalar[0].veri !== undefined) {
            const { veri, duraklama, onay } = okumalar.shift();
            const token = onay ?? duraklama;
            if (veri === false) {
                eksik = true;
                window.showToast?.('Ses parçası okunamadı. Metni kontrol edin.', 'warning');
            }
            if (veri) {
                const kimlik = token ?? temizlemeJetonu;
                const paket = kimlik == null ? veri : { token: kimlik, veri };
                if (token != null && eksik) paket.ok = false;
                Shiny.setInputValue(nsPrefix + "-audio_chunk", paket, { priority: "event" });
            } else if (token != null) {
                Shiny.setInputValue(nsPrefix + "-audio_final", { token, ok: !eksik }, { priority: "event" });
            }
            if (onay != null) return stopAndCleanup(nsPrefix);
        }
        if (!stream && !mediaRecorder && !okumalar.length) return stopAndCleanup(nsPrefix);
        if (!okumalar.length && mediaRecorder?.sureDoldu && mediaRecorder.state === 'recording') {
            mediaRecorder.stop();
        } else if (!restartTimer) kaydiBaslat(nsPrefix);
    }

    function startRecordingLoop(stream, nsPrefix) {
        try {
            mediaRecorder = new MediaRecorder(stream, { mimeType: 'audio/webm' });
        } catch {
            mediaRecorder = new MediaRecorder(stream);
        }
        const kayit = mediaRecorder;
        const beklemeJetonu = lifecycleToken;
        const audioChunks = [];
        kayit.maxRMS = null;
        kayit.sonOlcum = Date.now();
        kayit.kesinti = false;
        kayit.addEventListener('dataavailable', event => {
            if (event.data.size > 0) audioChunks.push(event.data);
        });
        function tamamla(veri) {
            if (beklemeJetonu !== lifecycleToken || !okumalar.includes(kayit) || kayit.veri !== undefined) return;
            kayit.veri = veri;
            siraylaGonder(nsPrefix);
        }
        kayit.addEventListener('error', () => { kayit.hata = true; });
        kayit.addEventListener('stop', () => {
            if (beklemeJetonu !== lifecycleToken || kayit !== mediaRecorder) return;
            clearTimeout(chunkTimer);
            chunkTimer = mediaRecorder = null;
            okumalar.push(kayit);
            ardisikHata = kayit.hata ? ardisikHata + 1 : 0;
            if (ardisikHata >= 2 && isRecordingActive) {
                kaydiKes(nsPrefix, 'Ses kaydı durdu. Metni kontrol edip yeniden deneyin.');
                return tamamla(null);
            }
            if (isRecordingActive) {
                const durum = barsElement?.closest('.modal')?.querySelector('.stt-status');
                if (durum) durum.textContent = 'Ses işleniyor';
                restartTimer = setTimeout(() => {
                    if (!isRecordingActive || beklemeJetonu !== lifecycleToken) return;
                    restartTimer = null;
                    kaydiBaslat(nsPrefix);
                }, 50);
            }
            if (kayit.hata) return tamamla(false);
            if (!kayit.kesinti && kayit.maxRMS != null && kayit.maxRMS < SILENCE_THRESHOLD &&
                Date.now() - kayit.sonOlcum <= 200 && kayit.olculdu) return tamamla(null);
            if (!audioChunks.length) return tamamla(false);
            try {
                const reader = new FileReader();
                reader.onloadend = () => tamamla(reader.result?.split(',')[1] || false);
                reader.readAsDataURL(new Blob(audioChunks, { type: 'audio/webm' }));
            } catch {
                tamamla(false);
            }
        });
        kayit.start();
        const durum = barsElement?.closest('.modal')?.querySelector('.stt-status');
        if (durum) durum.textContent = 'Dinleniyor';
        chunkTimer = setTimeout(() => {
            if (kayit !== mediaRecorder || kayit.state !== 'recording') return;
            // Önceki okuma bitmeden ikinci bir olağan paket oluşturma.
            if (okumalar.length) kayit.sureDoldu = true;
            else kayit.stop();
        }, CHUNK_INTERVAL_MS);
    }

    function clearRecording(nsPrefix, token) {
        const devam = isRecordingActive;
        stopRecording(nsPrefix);
        mediaRecorder = null;
        okumalar.length = 0;
        eksik = false;
        temizlemeJetonu = token;
        if (devam) startRecording(nsPrefix);
    }

    function finalize(nsPrefix, token) {
        const son = mediaRecorder || okumalar.at(-1);
        if (son) son.onay = token;
        stopRecording(nsPrefix);
        microphoneOff();
        if (stream) stream.getTracks().forEach(track => track.stop());
        if (!son) {
            const ok = !!stream && !eksik;
            stopAndCleanup(nsPrefix);
            Shiny.setInputValue(nsPrefix + "-audio_final", { token, ok }, { priority: "event" });
        }
    }

    function stopRecording(nsPrefix, duraklama) {
        const son = mediaRecorder || okumalar.at(-1);
        if (duraklama != null && son && son.duraklama == null) {
            son.duraklama = duraklama;
        } else if (duraklama != null) {
            Shiny.setInputValue(nsPrefix + "-audio_final", { token: duraklama, ok: !!(stream || barsElement) && !eksik }, { priority: "event" });
        }
        isRecordingActive = false;
        currentMode = MODES.IDLE;
        if (chunkTimer) {
            clearTimeout(chunkTimer);
            chunkTimer = null;
        }
        if (restartTimer) {
            clearTimeout(restartTimer);
            restartTimer = null;
        }
        if (mediaRecorder && mediaRecorder.state === "recording") {
            mediaRecorder.stop();
        }
    }
    
    function startRecording(nsPrefix) {
        if (!stream) {
            if (barsElement && !eksik) isRecordingActive = true;
            return;
        }
        if (!isRecordingActive && mediaRecorder?.onay == null && okumalar.at(-1)?.onay == null) {
            isRecordingActive = true;
            currentMode = MODES.LISTENING;
            kaydiBaslat(nsPrefix);
        }
    }
    
		function stopAndCleanup(nsPrefix) {
            microphoneOff();
			unbindModalHiddenCleanup();

			lifecycleToken++;
            okumalar.length = 0;
            eksik = false;
			isRecordingActive = false;
			currentMode = MODES.IDLE;
        if (chunkTimer) {
            clearTimeout(chunkTimer);
            chunkTimer = null;
        }
        if (restartTimer) {
            clearTimeout(restartTimer);
            restartTimer = null;
        }
        if (timerInterval) clearInterval(timerInterval);
        if (animationId) cancelAnimationFrame(animationId);
        
        if (mediaRecorder && mediaRecorder.state !== "inactive") mediaRecorder.stop();
        if (stream) stream.getTracks().forEach(track => track.stop());
        if (audioContext) {
            audioContext.close();
            audioContext = null;
        }
        
		mediaRecorder = null;
		stream = null;
		barsElement = null;
		barItems = [];

		// STT bitti: müziği yumuşak geçişle normale döndür
		restoreMusicAfterSTT();
    }
    
    return {
        init: init,
        clearRecording: clearRecording,
        finalize: finalize,
        startRecording: startRecording,
        stopRecording: stopRecording,
        stopAndCleanup: stopAndCleanup
    };
})();

Shiny.addCustomMessageHandler('initSTT', function(msg) {
    window.STT_Client.init(msg);
});