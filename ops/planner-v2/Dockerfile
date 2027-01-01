FROM node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e AS runtime
WORKDIR /app
RUN corepack enable && corepack prepare pnpm@10.34.5 --activate
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY packages/core/package.json packages/core/package.json
COPY packages/contracts/package.json packages/contracts/package.json
COPY packages/shared/package.json packages/shared/package.json
COPY packages/ui/package.json packages/ui/package.json
COPY packages/adapter-openai/package.json packages/adapter-openai/package.json
COPY packages/adapter-supabase/package.json packages/adapter-supabase/package.json
COPY packages/pricing-dry-run/package.json packages/pricing-dry-run/package.json
COPY apps/web/package.json apps/web/package.json
COPY scripts/agents/package.json scripts/agents/package.json
RUN pnpm install --frozen-lockfile
COPY . .
ENV NEXT_TELEMETRY_DISABLED=1
RUN pnpm --filter @compra-car/web build
ENV BOOTSY_PLANNER_REQUIRE_EXPLICIT=true
ARG SOURCE_SHA=UNPINNED_LOCAL_BUILD
LABEL org.opencontainers.image.revision=$SOURCE_SHA

FROM runtime AS web
LABEL bootsy.service="web" bootsy.release="M42A4_CANDIDATE"
EXPOSE 3000
CMD ["pnpm", "--filter", "@compra-car/web", "start"]

FROM runtime AS worker
LABEL bootsy.service="worker" bootsy.release="M42A4_CANDIDATE"
WORKDIR /app/scripts/agents
CMD ["pnpm", "exec", "tsx", "agent-job-worker.ts"]

FROM runtime AS scheduler
LABEL bootsy.service="scheduler" bootsy.release="M42A4_CANDIDATE"
WORKDIR /app/scripts/agents
CMD ["pnpm", "exec", "tsx", "watcher-scheduler-cli.ts"]

FROM runtime AS consumer
LABEL bootsy.service="consumer" bootsy.release="M42A4_CANDIDATE"
WORKDIR /app/scripts/agents
CMD ["pnpm", "exec", "tsx", "watcher-schedule-consumer-cli.ts", "--once"]

FROM runtime AS ai-worker
LABEL bootsy.service="ai-worker" bootsy.release="M42A4_CANDIDATE"
WORKDIR /app/scripts/agents
CMD ["pnpm", "exec", "tsx", "watcher-ai-automation-cli.ts", "--once"]
