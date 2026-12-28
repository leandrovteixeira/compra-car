const publicQaOrigin = 'https://compra-carqa.up.railway.app';

/** Trust deployment configuration, never Host/X-Forwarded-Host supplied by a caller. */
export function trustedQaWriteOrigin(request: Request): boolean {
  const origin = request.headers.get('origin');
  if (!origin || request.headers.get('sec-fetch-site') === 'cross-site') return false;
  if (process.env.APP_ENV === 'qa') return origin === publicQaOrigin;
  return false;
}
