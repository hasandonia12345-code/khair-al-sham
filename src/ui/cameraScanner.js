// Offline-friendly rear camera barcode scanner using browser native BarcodeDetector API

const SUPPORTED_FORMATS = [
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
    'position:fixed;inset:0;z-index:100;background:rgba(0,0,0,0.88);display:flex;flex-direction:column;align-items:center;justify-content:center;padding:16px;gap:12px;';

  overlay.innerHTML = `
    <div style="color:#fff;font-weight:800;font-size:1.05rem;">وجّه الكاميرا نحو الباركود</div>
    <div style="position:relative;width:100%;max-width:420px;border-radius:14px;overflow:hidden;border:2px solid #22c55e;background:#000;">
      <video id="camera-scanner-video" autoplay playsinline muted style="width:100%;display:block;max-height:60vh;object-fit:cover;"></video>
      <div style="position:absolute;left:10%;right:10%;top:50%;height:2px;background:#ef4444;box-shadow:0 0 8px #ef4444;"></div>
    </div>
    <button type="button" id="camera-scanner-close" class="btn btn-danger" style="min-width:160px;">إغلاق الكاميرا</button>
  `;

  document.body.appendChild(overlay);

  const video = overlay.querySelector('#camera-scanner-video');
  const closeBtn = overlay.querySelector('#camera-scanner-close');

  let stream = null;
  let stopped = false;
  let rafId = null;

  function cleanup() {
    stopped = true;
    if (rafId) cancelAnimationFrame(rafId);
    if (stream) {
      stream.getTracks().forEach((track) => track.stop());
      stream = null;
    }
    overlay.remove();
  }

  closeBtn.addEventListener('click', cleanup);

  let detector;
  try {
    detector = new window.BarcodeDetector({ formats: SUPPORTED_FORMATS });
  } catch {
    detector = new window.BarcodeDetector();
  }

  navigator.mediaDevices
    .getUserMedia({
      video: { facingMode: { ideal: 'environment' } },
      audio: false,
    })
    .then(async (mediaStream) => {
      if (stopped) {
        mediaStream.getTracks().forEach((t) => t.stop());
        return;
      }
      stream = mediaStream;
      video.srcObject = stream;
      await video.play();

      async function scanFrame() {
        if (stopped) return;
        try {
          if (video.readyState >= 2) {
            const barcodes = await detector.detect(video);
            if (barcodes && barcodes.length > 0 && barcodes[0].rawValue) {
              const code = String(barcodes[0].rawValue).trim();
              if (navigator.vibrate) navigator.vibrate(80);
              cleanup();
              onDetected(code);
              return;
            }
          }
        } catch {
          // Ignore transient frame detection errors and keep scanning
        }
        rafId = requestAnimationFrame(scanFrame);
      }

      rafId = requestAnimationFrame(scanFrame);
    })
    .catch(() => {
      cleanup();
      onError('تعذر فتح الكاميرا — تأكد من السماح بإذن الكاميرا للمتصفح.');
    });
}
