/** Reused bounded text-layer extraction; no OCR, provider or network calls. */
export async function commercialPdfText(bytes: Uint8Array): Promise<string> {
  const { getDocumentProxy } = await import('unpdf');
  const pdf = await getDocumentProxy(bytes.slice());
  try {
    if (pdf.numPages > 80) throw Error('PDF_PAGE_LIMIT');
    let body = '';
    for (let page = 1; page <= pdf.numPages; page++) {
      const sheet = await pdf.getPage(page),
        content = await sheet.getTextContent();
      body += content.items.map((item) => ('str' in item ? item.str : '')).join(' ') + '\n';
      sheet.cleanup();
      if (body.length > 300000) throw Error('PDF_TEXT_LIMIT');
    }
    return body.trim();
  } finally {
    await pdf.loadingTask.destroy();
  }
}
