import type { MsrpReference } from '@compra-car/core';
export function MsrpNote({ value }: { value?: MsrpReference }) {
  if (!value?.isLastKnown) return null;
  const date = value.lastObservedAt
    ? new Date(value.lastObservedAt).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' })
    : null;
  return (
    <span className="block text-xs font-normal text-[#526670]">
      Último MSRP conhecido
      {date && <span className="block">Observado em {date}</span>}
      {value.source?.startsWith('https://') ? (
        <a
          className="block underline"
          href={value.source}
          rel="noopener noreferrer"
          target="_blank"
        >
          Consultar fonte
        </a>
      ) : value.source ? (
        <span className="block break-all">{value.source}</span>
      ) : null}
    </span>
  );
}
