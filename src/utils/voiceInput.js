const ARABIC_INDIC_DIGITS = {
  '٠': '0',
  '١': '1',
  '٢': '2',
  '٣': '3',
  '٤': '4',
  '٥': '5',
  '٦': '6',
  '٧': '7',
  '٨': '8',
  '٩': '9',
  '٫': '.',
  '٬': '',
};

let activeRecognition = null;
let activeButton = null;

export function getSpeechRecognitionCtor(win = typeof window !== 'undefined' ? window : null) {
  if (!win) return null;
  return win.SpeechRecognition || win.webkitSpeechRecognition || null;
}

export function isVoiceSupported(win = typeof window !== 'undefined' ? window : null) {
  return typeof getSpeechRecognitionCtor(win) === 'function';
}

export function parseArabicDigits(text) {
  return String(text ?? '').replace(/[٠-٩٫٬]/g, (ch) => ARABIC_INDIC_DIGITS[ch] ?? ch);
}

export function isLikelyBarcode(raw) {
  const normalized = parseArabicDigits(raw).trim();
  if (!normalized || /\s/.test(normalized)) return false;
  if (/[\u0600-\u06FF]/.test(normalized)) return false;
  return /^[A-Za-z0-9\-_./]+$/.test(normalized);
}

export function cleanVoiceText(raw) {
  return parseArabicDigits(raw)
    .trim()
    .replace(/[،,.؟?!؛;]+$/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

export function parseSpokenProductEntry(rawText) {
  let working = cleanVoiceText(rawText);
  if (!working) {
    return { name: '', price: null, currency: null, unit: null };
  }

  let unit = null;
  if (/(?:^|\s)(بالكيلو|كيلو\s+وزن)(?:\s|$)/.test(working)) {
    unit = 'kg';
    working = working.replace(/(?:^|\s)(بالكيلو|كيلو\s+وزن)(?=\s|$)/g, ' ').trim();
  }

  let price = null;
  let currency = null;

  // Match explicit price keyword: "سعر 1.5 دولار", "بسعر 18000 ليرة", "السعر 2.25"
  const priceMatch = working.match(
    /(?:^|\s)(?:بسعر|السعر|سعر)\s+(\d+(?:[.,]\d+)?)\s*(دولار|دولاراً|ليرة|ليره|ل\.?س|\$)?(?=\s|$)/i
  );

  if (priceMatch) {
    price = priceMatch[1].replace(',', '.');
    const curWord = (priceMatch[2] || '').toLowerCase();
    if (curWord === 'دولار' || curWord === 'دولاراً' || curWord === '$') {
      currency = 'usd';
    } else if (curWord === 'ليرة' || curWord === 'ليره' || curWord === 'ل.س' || curWord === 'لس') {
      currency = 'syp';
    }
    working = working.replace(priceMatch[0], ' ').replace(/\s+/g, ' ').trim();
  } else {
    // Fallback: trailing "<number> دولار" or "<number> ليرة" without "سعر" keyword
    const trailingCurrencyMatch = working.match(
      /(?:^|\s)(\d+(?:[.,]\d+)?)\s*(دولار|دولاراً|ليرة|ليره|ل\.?س|\$)$/i
    );
    if (trailingCurrencyMatch) {
      price = trailingCurrencyMatch[1].replace(',', '.');
      const curWord = trailingCurrencyMatch[2].toLowerCase();
      currency = curWord === 'دولار' || curWord === 'دولاراً' || curWord === '$' ? 'usd' : 'syp';
      working = working.slice(0, trailingCurrencyMatch.index).trim();
    }
  }

  return {
    name: cleanVoiceText(working),
    price,
    currency,
    unit,
  };
}

export function getVoiceErrorMessage(code) {
  switch (code) {
    case 'unsupported':
      return 'هذا المتصفح لا يدعم الإدخال الصوتي. يُفضّل استخدام Chrome على أندرويد أو سطح المكتب.';
    case 'not-allowed':
    case 'service-not-allowed':
      return 'تم رفض إذن الميكروفون. فعّل إذن الميكروفون من إعدادات المتصفح ثم أعد المحاولة.';
    case 'no-speech':
      return 'لم يُلتقط أي صوت. اضغط زر الميكروفون وتحدث بوضوح.';
    case 'audio-capture':
      return 'لم يُعثر على ميكروفون متاح على هذا الجهاز.';
    case 'network':
      return 'تعذّر التعرف على الصوت — يحتاج Chrome إلى اتصال بالإنترنت أو حزمة اللغة العربية غير المتصلة.';
    case 'aborted':
      return '';
    default:
      return 'تعذّر إتمام الإدخال الصوتي، حاول مرة أخرى.';
  }
}

export function stopActiveVoiceInput() {
  if (activeRecognition) {
    try {
      activeRecognition.abort();
    } catch {
      // Ignore abort errors when already stopped
    }
  }
  if (activeButton) {
    activeButton.classList.remove('listening');
    activeButton.setAttribute('aria-pressed', 'false');
    activeButton = null;
  }
  activeRecognition = null;
}

export function startArabicVoiceInput({
  button = null,
  lang = 'ar-SA',
  onResult,
  onError,
  onStateChange,
} = {}) {
  if (activeRecognition && activeButton && button && activeButton === button) {
    stopActiveVoiceInput();
    onStateChange?.('idle');
    return null;
  }

  stopActiveVoiceInput();

  const RecognitionCtor = getSpeechRecognitionCtor();
  if (!RecognitionCtor) {
    onError?.(getVoiceErrorMessage('unsupported'));
    onStateChange?.('error');
    return null;
  }

  const recognition = new RecognitionCtor();
  recognition.lang = lang;
  recognition.interimResults = false;
  recognition.maxAlternatives = 1;
  recognition.continuous = false;

  activeRecognition = recognition;
  activeButton = button;

  if (button) {
    button.classList.add('listening');
    button.setAttribute('aria-pressed', 'true');
  }
  onStateChange?.('listening');

  recognition.onresult = (event) => {
    const transcript = event?.results?.[0]?.[0]?.transcript || '';
    const cleaned = cleanVoiceText(transcript);
    if (cleaned) {
      onResult?.(cleaned, transcript);
    }
  };

  recognition.onerror = (event) => {
    const msg = getVoiceErrorMessage(event?.error);
    if (msg) {
      onError?.(msg);
    }
  };

  recognition.onend = () => {
    if (activeRecognition === recognition) {
      if (activeButton) {
        activeButton.classList.remove('listening');
        activeButton.setAttribute('aria-pressed', 'false');
        activeButton = null;
      }
      activeRecognition = null;
    }
    onStateChange?.('idle');
  };

  try {
    recognition.start();
    return recognition;
  } catch {
    stopActiveVoiceInput();
    onError?.(getVoiceErrorMessage('unknown'));
    onStateChange?.('error');
    return null;
  }
}
