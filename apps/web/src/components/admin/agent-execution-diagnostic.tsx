/** Admin-only metadata. Deliberately ignores provider bodies, prompts and unknown keys. */
export function AgentExecutionDiagnostic({ value }: { value: unknown }) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const d = value as Record<string, unknown>;
  const stages = new Set([
    'EVENT_REPLAN',
    'SETUP',
    'SOURCE_RESEARCH',
    'REQUEST_VALIDATION',
    'TOKEN_COUNT',
    'AUTHORIZATION',
    'SDK_RESPONSES',
    'GLOBAL_AI_GATE',
    'PROVIDER_TRANSPORT',
    'RESPONSE_USAGE',
    'RESPONSE_PARSING',
    'PERSIST_MAPPINGS',
    'PERSIST_USAGE',
    'PERSIST_REPORT',
    'PERSIST_RESULT',
    'COMPLETE_JOB',
    'PERSIST_RECEIPT',
  ]);
  const rows: [string, string][] = [];
  const choice = (key: string, label: string, choices: Set<string>) => {
    if (typeof d[key] === 'string' && choices.has(d[key])) rows.push([label, d[key]]);
  };
  choice('stage', 'Etapa', stages);
  choice(
    'providerErrorCode',
    'Código do provedor',
    new Set([
      'invalid_api_key',
      'model_not_found',
      'insufficient_quota',
      'rate_limit_exceeded',
      'invalid_request_error',
      'unsupported_parameter',
      'unsupported_value',
      'invalid_value',
      'context_length_exceeded',
      'server_error',
      'invalid_json_schema',
    ]),
  );
  choice(
    'providerErrorParam',
    'Parâmetro',
    new Set([
      'model',
      'input',
      'instructions',
      'max_output_tokens',
      'service_tier',
      'prompt_cache_retention',
      'reasoning.effort',
      'text.format',
      'text.format.schema',
      'store',
    ]),
  );
  choice(
    'sendState',
    'Envio',
    new Set(['NOT_STARTED', 'STARTED', 'RESPONSE_RECEIVED', 'UNCERTAIN']),
  );
  choice(
    'resultState',
    'Resultado',
    new Set(['NOT_PERSISTED', 'PERSISTING', 'PERSISTED', 'UNCERTAIN']),
  );
  for (const [key, label, pattern] of [
    ['providerRequestId', 'Request ID', /^req_[a-zA-Z0-9_-]{1,150}$/u],
    ['providerResponseId', 'Response ID', /^resp_[a-zA-Z0-9_-]{1,150}$/u],
    ['attemptId', 'Tentativa', /^[a-f0-9-]{36}$/iu],
    ['requestHash', 'Hash', /^[a-f0-9]{64}$/u],
    ['model', 'Modelo', /^gpt-[a-z0-9.-]{1,60}$/u],
  ] as const) {
    if (typeof d[key] === 'string' && pattern.test(d[key])) rows.push([label, d[key]]);
  }
  for (const [key, label] of [
    ['httpStatus', 'HTTP'],
    ['durationMs', 'Duração (ms)'],
    ['countedInputTokens', 'Contador oficial (tokens)'],
  ] as const) {
    if (typeof d[key] === 'number' && Number.isSafeInteger(d[key]) && d[key] >= 0)
      rows.push([label, String(d[key])]);
  }
  if (!rows.length) return null;
  return (
    <dl className="space-y-1 break-all">
      {rows.map(([label, text]) => (
        <div key={label}>
          <dt className="inline font-medium">{label}: </dt>
          <dd className="inline">{text}</dd>
        </div>
      ))}
    </dl>
  );
}
