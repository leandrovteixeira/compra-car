import { guardedOpenAiFetch } from '@compra-car/adapter-openai';
import type { flightLedger } from '@compra-car/adapter-supabase';

export async function executeFlightReview(
  ledger: ReturnType<typeof flightLedger>,
  env = process.env,
  transport: typeof fetch = fetch,
) {
  try {
    const key = env.OPENAI_API_KEY?.trim();
    if (!key || env.APP_ENV !== 'qa') throw Error('FLIGHT_CONFIGURATION');
    const body = await ledger.reserve();
    const wire = JSON.parse(body);
    if (
      wire.model !== 'gpt-4.1-mini-2025-04-14' ||
      wire.store !== false ||
      wire.max_output_tokens !== 800 ||
      wire.tools ||
      Buffer.byteLength(body) + 1024 > 8192
    )
      throw Error('INVALID_WIRE');
    const response = await guardedOpenAiFetch(
      'MMV_DISCOVERY',
      transport,
      env,
    )('https://api.openai.com/v1/responses', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
      body,
      redirect: 'error',
      signal: AbortSignal.timeout(90000),
    });
    if (!response.ok) throw Error('RECEIPT_MISSING');
    const result = await response.json();
    const {
      input_tokens: input,
      output_tokens: output,
      total_tokens: total,
      input_tokens_details: details,
    } = result.usage;
    if (
      ![input, output, total].every(Number.isSafeInteger) ||
      input + output !== total ||
      result.model !== wire.model ||
      !result.id
    )
      throw Error('INCOMPLETE_USAGE');
    const assessment =
      result.status === 'completed' && Array.isArray(result.output)
        ? result.output
            .flatMap((part: { type: string; content?: { type: string; text?: string }[] }) =>
              part.type === 'message' && Array.isArray(part.content)
                ? part.content
                    .filter((c) => c.type === 'output_text' && typeof c.text === 'string')
                    .map((c) => c.text)
                : [],
            )
            .join('\n')
            .slice(0, 5000)
        : '';
    return await ledger.finish({
      id: result.id,
      model: result.model,
      input,
      output,
      cached: details?.cached_tokens ?? 0,
      assessment,
    });
  } catch {
    // The database alone distinguishes no send, uncertain send and a committed receipt.
    return ledger.finish(null);
  }
}
