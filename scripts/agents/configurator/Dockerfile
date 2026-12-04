FROM node:22-bookworm-slim
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright BROWSER_WORKER_HOST=0.0.0.0
WORKDIR /workspace
RUN corepack enable && corepack prepare pnpm@10.34.5 --activate
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml turbo.json tsconfig.base.json ./
COPY packages ./packages
COPY scripts ./scripts
RUN pnpm --filter @compra-car/agents... install --frozen-lockfile \
    && pnpm --filter @compra-car/agents exec playwright-core install --with-deps chromium \
    && pnpm exec turbo run build --filter=@compra-car/agents... \
    && chmod -R a+rX /workspace /ms-playwright
USER node
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s CMD ["node", "-e", "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/healthz').then(r=>{if(!r.ok)process.exitCode=1}).catch(()=>{process.exitCode=1})"]
CMD ["node", "scripts/agents/node_modules/tsx/dist/cli.mjs", "scripts/agents/configurator/browser-worker-server.ts"]
