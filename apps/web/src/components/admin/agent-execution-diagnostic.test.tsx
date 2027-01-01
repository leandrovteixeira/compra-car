import { renderToStaticMarkup } from 'react-dom/server';
import { describe, it, expect } from 'vitest';
import { AgentExecutionDiagnostic } from './agent-execution-diagnostic';
describe('safe execution metadata in Flight Control', () => {
  it('exposes stage, state, HTTP and IDs while ignoring sensitive and unknown data', () => {
    const html = renderToStaticMarkup(
      <AgentExecutionDiagnostic
        value={{
          stage: 'RESPONSE_PARSING',
          sendState: 'RESPONSE_RECEIVED',
          resultState: 'UNCERTAIN',
          httpStatus: 200,
          providerRequestId: 'req_fixture',
          providerResponseId: 'resp_fixture',
          durationMs: 810,
          attemptId: 'secret-token',
          requestHash: 'b'.repeat(64),
          prompt: 'secret prompt',
          message: 'secret error',
          Authorization: 'Bearer secret',
          body: { apiKey: 'secret' },
          output_text: 'secret result',
        }}
      />,
    );
    expect(html).toContain('RESPONSE_PARSING');
    expect(html).toContain('req_fixture');
    expect(html).toContain('resp_fixture');
    expect(html).toContain('810');
    expect(html).not.toContain('secret');
  });
  it('does not render unrecognized diagnostics or legacy absence', () => {
    for (const value of [
      null,
      undefined,
      'secret',
      { stage: 'secret', sendState: 'secret', providerRequestId: 'sk_secret' },
    ])
      expect(renderToStaticMarkup(<AgentExecutionDiagnostic value={value} />)).toBe('');
  });
});
