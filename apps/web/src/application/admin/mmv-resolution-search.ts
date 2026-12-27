/** One live request, including transports that finish after AbortSignal was ignored. */
export class LatestMmvRequest {
  private generation = 0;
  private controller: AbortController | null = null;

  cancel() {
    this.generation++;
    this.controller?.abort();
  }

  async run<T>(
    url: string,
    accept: (result: T) => void,
    fail: (message: string) => void,
    transport: typeof fetch = fetch,
  ) {
    this.cancel();
    const generation = this.generation;
    this.controller = new AbortController();
    try {
      const response = await transport(url, { signal: this.controller.signal, cache: 'no-store' });
      const result = await response.json();
      if (generation !== this.generation) return;
      if (!response.ok) throw new Error(result.error || 'Erro ao consultar o catálogo MMV.');
      accept(result as T);
    } catch (error) {
      if (generation !== this.generation) return;
      fail(error instanceof Error ? error.message : 'Erro ao consultar o catálogo MMV.');
    }
  }
}
