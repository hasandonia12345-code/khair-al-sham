// Offline-friendly rear camera barcode scanner using browser native BarcodeDetector API
// Uses HD constraints, continuous autofocus, offscreen canvas frame capture, and optional torch

const PREFERRED_FORMATS = [
  'ean_13',
  'ean_8',
  'upc_a',
  'upc_e',
  'code_128',
  'code_39',
  'code_93',
  'codabar',
  'itf',
  'qr_code',
];

async function createDetector() {
  if (typeof window.BarcodeDetector.getSupportedFormats === 'function') {
    const supported = await window.BarcodeDetector.getSupportedFormats();
    const usable = PREFERRED_FORMATS.filter((f) => supported.includes(f));
    if (usable.length > 0) {
      return new window.BarcodeDetector({ formats: usable });
    }
  }
  return new window.BarcodeDetector();
}

export function openCameraScanner({ onDetected, onError }) {
  if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
    onError('الكاميرا غير متاحة في هذا المتصفح (تأكد من فتح التطبيق عبر HTTPS أو localhost).');
    return;
  }

  if (typeof window.BarcodeDetector === 'undefined') {
    onError('المسح بالكاميرا مدعوم مباشرةً على متصفح Chrome في أندرويد. يمكنك استخدام جهاز الباركود الخارجي أو الكتابة اليدوية.');
    return;
  }

  const overlay = document.createElement('div');
  overlay.style.cssText =
    'position:fixed;inset:0;z-index:100;background:rgba(0,0,0,0.92);display:flex;flex-direction:column;align-items:center;justify-content:center;padding:16px;gap:12px;';

  overlay.innerHTML = `
    <div style="color:#fff;font-weight:800;font-size:1.05rem;">وجّه الكاميرا نحو الباركود (مسافة 15–20 سم)</div>
    <div style="position:relative;width:100%;max-width:440px;border-radius:14px;overflow:hidden;border:2px solid #22c55e;background:#000;">
      <video id="camera-scanner-video" autoplay playsinline muted style="width:100%;display:block;max-height:58vh;object-fit:cover;"></video>
      <div style="position:absolute;left:8%;right:8%;top:50%;height:2px;background:#ef4444;box-shadow:0 0 8px #ef4444;"></div>
    </div>
    <div id="camera-scanner-status" style="color:#cbd5e1;font-size:0.86rem;">جاري تشغيل الكاميرا...</div>
    <div style="display:flex;gap:10px;">
      <button type="button" id="camera-scanner-torch" class="btn btn-secondary hidden">🔦 فلاش</button>
      <button type="button" id="camera-scanner-close" class="btn btn-danger" style="min-width:140px;">إغلاق</button>
    </div>
  `;

  document.body.appendChild(overlay);

  const video = overlay.querySelector('#camera-scanner-video');
  const statusEl = overlay.querySelector('#camera-scanner-status');
  const torchBtn = overlay.querySelector('#camera-scanner-torch');
  const closeBtn = overlay.querySelector('#camera-scanner-close');

  const canvas = document.createElement('canvas');
  const ctx = canvas.getContext('2d', { willReadFrequently: true });

  let stream = null;
  let videoTrack = null;
  let torchOn = false;
  let stopped = false;
  let timerId = null;

  function cleanup() {
    stopped = true;
    if (timerId) clearTimeout(timerId);
    if (stream) {
      stream.getTracks().forEach((track) => track.stop());
      stream = null;
    }
    overlay.remove();
  }

  closeBtn.addEventListener('click', cleanup);

  torchBtn.addEventListener('click', async () => {
    if (!videoTrack) return;
    try {
      torchOn = !torchOn;
      await videoTrack.applyConstraints({ advanced: [{ torch: torchOn }] });
      torchBtn.textContent = torchOn ? '🔦 إطفاء الفلاش' : '🔦 فلاش';
    } catch {
      torchBtn.classList.add('hidden');
    }
  });

  (async () => {
    try {
      const detector = await createDetector();
      const mediaStream = await navigator.mediaDevices.getUserMedia({
        video: {
          facingMode: { ideal: 'environment' },
          width: { ideal: 1280 },
          height: { ideal: 720 },
        },
        audio: false,
      });

      if (stopped) {
        mediaStream.getTracks().forEach((t) => t.stop());
        return;
      }

      stream = mediaStream;
      videoTrack = stream.getVideoTracks()[0] || null;
      video.srcObject = stream;
      await video.play();

      if (videoTrack && typeof videoTrack.getCapabilities === 'function') {
        const caps = videoTrack.getCapabilities();
        if (caps.focusMode && caps.focusMode.includes('continuous')) {
          videoTrack.applyConstraints({ advanced: [{ focusMode: 'continuous' }] }).catch(() => {});
        }
        if (caps.torch) {
          torchBtn.classList.remove('hidden');
        }
      }

      statusEl.textContent = 'جاري البحث عن باركود...';

      async function scanLoop() {
        if (stopped) return;
        try {
          if (video.readyState >= 2 && video.videoWidth > 0 && video.videoHeight > 0) {
            if (canvas.width !== video.videoWidth || canvas.height !== video.videoHeight) {
              canvas.width = video.videoWidth;
              canvas.height = video.videoHeight;
            }
            ctx.drawImage(video, 0, 0, canvas.width, canvas.height);

            let barcodes = await detector.detect(canvas);
            if (!barcodes || barcodes.length === 0) {
              barcodes = await detector.detect(video);
            }

            if (barcodes && barcodes.length > 0 && barcodes[0].rawValue) {
              const code = String(barcodes[0].rawValue).trim();
              if (navigator.vibrate) navigator.vibrate(80);
              cleanup();
              onDetected(code);
              return;
            }
          }
        } catch (err) {
          statusEl.textContent = `مشكلة في قراءة الإطار: ${err?.message || 'غير معروف'}`;
        }

        if (!stopped) {
          timerId = setTimeout(scanLoop, 150);
        }
      }

      timerId = setTimeout(scanLoop, 200);
    } catch {
      cleanup();
      onError('تعذر فتح الكاميرا — تأكد من السماح بإذن الكاميرا للمتصفح.');
    }
  })();
}
