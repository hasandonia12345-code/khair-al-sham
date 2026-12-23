// Zero-dependency browser .xlsx reader using native DecompressionStream + DOMParser

async function inflateRaw(compressedBytes) {
  if (typeof DecompressionStream === 'undefined') {
    throw new Error('المتصفح لا يدعم قراءة ملفات .xlsx مباشرة — احفظ الملف بصيغة CSV UTF-8 من إكسل وأعد رفعه.');
  }
  const stream = new Blob([compressedBytes]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
  const buffer = await new Response(stream).arrayBuffer();
  return new Uint8Array(buffer);
}

async function unzipXlsxEntries(arrayBuffer) {
  const bytes = new Uint8Array(arrayBuffer);
  const view = new DataView(arrayBuffer);

  // Locate End of Central Directory (EOCD) signature 0x06054b50
  let eocdOffset = -1;
  for (let i = bytes.length - 22; i >= Math.max(0, bytes.length - 65557); i -= 1) {
    if (view.getUint32(i, true) === 0x06054b50) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset < 0) {
    throw new Error('ملف الإكسل غير صالح أو تالف');
  }

  const cdEntries = view.getUint16(eocdOffset + 10, true);
  let cdOffset = view.getUint32(eocdOffset + 16, true);
  const decoder = new TextDecoder('utf-8');
  const files = new Map();

  for (let i = 0; i < cdEntries; i += 1) {
    if (view.getUint32(cdOffset, true) !== 0x02014b50) break;
    const compressionMethod = view.getUint16(cdOffset + 10, true);
    const compressedSize = view.getUint32(cdOffset + 20, true);
    const nameLen = view.getUint16(cdOffset + 28, true);
    const extraLen = view.getUint16(cdOffset + 30, true);
    const commentLen = view.getUint16(cdOffset + 32, true);
    const localHeaderOffset = view.getUint32(cdOffset + 42, true);
    const fileName = decoder.decode(bytes.subarray(cdOffset + 46, cdOffset + 46 + nameLen));

    cdOffset += 46 + nameLen + extraLen + commentLen;

    if (
      fileName === 'xl/sharedStrings.xml' ||
      fileName === 'xl/worksheets/sheet1.xml'
    ) {
      const localNameLen = view.getUint16(localHeaderOffset + 26, true);
      const localExtraLen = view.getUint16(localHeaderOffset + 28, true);
      const dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
      const rawData = bytes.subarray(dataStart, dataStart + compressedSize);
      const contentBytes = compressionMethod === 8 ? await inflateRaw(rawData) : rawData;
      files.set(fileName, decoder.decode(contentBytes));
    }
  }

  return files;
}

function colLettersToIndex(ref) {
  const letters = (ref || '').replace(/[0-9]/g, '').toUpperCase();
  let index = 0;
  for (let i = 0; i < letters.length; i += 1) {
    index = index * 26 + (letters.charCodeAt(i) - 64);
  }
  return Math.max(0, index - 1);
}

export async function readXlsxRows(arrayBuffer) {
  const files = await unzipXlsxEntries(arrayBuffer);
  const sheetXml = files.get('xl/worksheets/sheet1.xml');
  if (!sheetXml) {
    throw new Error('لم يتم العثور على الورقة الأولى داخل ملف الإكسل');
  }

  const parser = new DOMParser();
  const sharedStrings = [];
  const ssXml = files.get('xl/sharedStrings.xml');
  if (ssXml) {
    const ssDoc = parser.parseFromString(ssXml, 'application/xml');
    ssDoc.querySelectorAll('si').forEach((si) => {
      const parts = [];
      si.querySelectorAll('t').forEach((t) => parts.push(t.textContent || ''));
      sharedStrings.push(parts.join(''));
    });
  }

  const sheetDoc = parser.parseFromString(sheetXml, 'application/xml');
  const rows = [];

  sheetDoc.querySelectorAll('sheetData > row').forEach((rowEl) => {
    const rowArr = [];
    rowEl.querySelectorAll('c').forEach((cellEl) => {
      const ref = cellEl.getAttribute('r') || '';
      const colIdx = colLettersToIndex(ref);
      const type = cellEl.getAttribute('t');
      let val = '';

      if (type === 's') {
        const idx = parseInt(cellEl.querySelector('v')?.textContent || '', 10);
        val = Number.isFinite(idx) ? sharedStrings[idx] || '' : '';
      } else if (type === 'inlineStr') {
        val = cellEl.querySelector('is t')?.textContent || '';
      } else {
        val = cellEl.querySelector('v')?.textContent || '';
      }

      while (rowArr.length <= colIdx) rowArr.push('');
      rowArr[colIdx] = String(val).trim();
    });
    rows.push(rowArr);
  });

  return rows;
}
