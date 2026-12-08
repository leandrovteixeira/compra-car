import { suggestEquipmentComponents } from './configurator-equipment-components';

export type SemanticKind = 'binary' | 'numeric' | 'scale';
export interface ComponentProposal {
  key: string;
  code?: string;
  kind: SemanticKind;
  value: string | number;
  unit?: string;
  expected: string;
}

export function semanticKey(text: string) {
  return text
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

const binaryRules: ReadonlyArray<[RegExp, string, string]> = [
  [
    /^aletas para trocas de marcha no volante paddle shifters$/,
    'CO_0003',
    'borboletas de troca de marcha',
  ],
  [/^assistente de centralizacao em faixas adas nivel 2$/, 'AD_0015', 'centralizacao na faixa'],
  [
    /^assistente de estacionamento park assistance$/,
    'SF_0033',
    'assistente inteligente de estacionamento',
  ],
  [
    /^assistente de partida em rampas hill start assist$/,
    'SF_0023',
    'assistente de partida em rampa',
  ],
  [
    /^controle de descida em rampas hill descent control$/,
    'SF_0024',
    'assistente de controle de descida',
  ],
  [/^controle de tracao$/, 'SF_0017', 'controle eletronico de tracao'],
  [/^detector de fadiga do motorista(?: ddd)?$/, 'AD_0023', 'monitoramento de fadiga do condutor'],
  [/^direcao eletrica$/, 'IN_0033', 'direcao com assistencia eletrica'],
  [
    /^freio de estacionamento eletronico$/,
    'SF_0029',
    'freio de estacionamento com acionamento eletronico',
  ],
  [
    /^piloto automatico adaptativo (?:adas nivel 2|com controle de velocidade acc)$/,
    'AD_0009',
    'piloto automatico adaptativo',
  ],
  [/^retrovisor interno eletrocromico$/, 'IN_0049', 'espelho retrovisor interno eletrocromico'],
  [
    /^retrovisores externos com rebatimento automatico$/,
    'EX_0028',
    'retrovisores externos com rebatimento eletrico',
  ],
  [/^retrovisores externos eletricos$/, 'EX_0027', 'retrovisores externos com ajustes eletricos'],
  [/^sensor de chuva$/, 'SF_0043', 'sensor de chuva com acionamento automatico'],
  [/^sensor de estacionamento dianteiro$/, 'SF_0031', 'sensores de estacionamento dianteiros'],
  [/^sensor de estacionamento traseiro$/, 'SF_0032', 'sensores de estacionamento traseiros'],
  [/^sistema auto hold$/, 'SF_0030', 'funcao auto hold'],
  [/^sistema de monitoramento de pontos cegos$/, 'AD_0018', 'monitoramento de ponto cego'],
  [
    /^sistema de monitoramento de pressao dos pneus$/,
    'SF_0042',
    'monitoramento de pressao dos pneus',
  ],
  [/^sistema de navegacao gps$/, 'CO_0024', 'navegacao gps'],
  [/^volante com acabamento em couro$/, 'IN_0037', 'volante revestido em couro'],
  [/^banco eletrico para o passageiro$/, 'IN_0009', 'banco do passageiro com ajustes eletricos'],
  [
    /^abertura eletronica do porta malas com sensor de presenca$/,
    'EX_0042',
    'porta malas com sensor de presenca',
  ],
];

function binary(code: string, expected: string): ComponentProposal {
  return { key: expected, code, kind: 'binary', value: 'STANDARD', expected };
}
function numeric(code: string, expected: string, value: number, unit: string): ComponentProposal {
  return { key: expected, code, kind: 'numeric', value, unit, expected };
}
function scale(code: string, expected: string, option: string): ComponentProposal {
  return { key: expected, code, kind: 'scale', value: option, expected };
}

export function automotiveComponents(label: string): ComponentProposal[] {
  const key = semanticKey(label);
  const rule = binaryRules.find(([test]) => test.test(key));
  if (rule) return [binary(rule[1], rule[2])];
  if (/^apple carplay e android auto com espelhamento sem fio$/.test(key))
    return [scale('CO_0023', 'conexao multimidia', 'Sem fio')];
  if (/^ar condicionado automatico dual zone$/.test(key))
    return [scale('CO_0036', 'ar condicionado', 'Duas zonas')];
  if (/^camera de estacionamento traseira$/.test(key))
    return [scale('SF_0034', 'camera rvm', 'Câmera de ré')];
  if (/^estepe de uso emergencial$/.test(key)) return [scale('EX_0005', 'estepe', 'Temporário')];
  if (/^far[oó]is full led/i.test(label))
    return [
      scale('EX_0009', 'farois dianteiros em led', 'Full LED'),
      ...(key.includes('assinatura em led') ? [{
        key:'assinatura em LED nos faróis',kind:'binary' as const,value:'STANDARD',
        expected:'assinatura em led nos farois',
      }] : []),
    ];
  if (/^teto solar eletrico e panoramico command view$/.test(key))
    return [scale('EX_0037', 'teto solar', 'Elétrico panorâmico')];
  if (
    /^(?:alerta de colisao com frenagem autonoma de emergencia e deteccao de pedestres ciclistas e veiculos|aviso de colisao frontal com frenagem de emergencia com deteccao de automoveis pedestres e ciclistas fcw peb)$/.test(
      key,
    )
  )
    return [
      ...(key.includes('frontal')
        ? [binary('AD_0003', 'colisao frontal com deteccao de veiculos pedestres e ciclistas')]
        : []),
      ...(key.includes('autonoma') ? [binary('AD_0004', 'frenagem de emergencia aeb')] : []),
    ];
  const power = key.match(/^motor turbo(?: hurricane)? flex( mhev)? com (\d+) cv de potencia$/);
  if (power)
    return [
      ...(power[1]
        ? [
            {
              key: 'potência divulgada MHEV',
              kind: 'numeric' as const,
              value: Number(power[2]),
              unit: 'cv',
              expected: 'potencia',
            },
          ]
        : [numeric('PW_0011', 'potencia maxima', Number(power[2]), 'cv')]),
      scale('PW_0006', 'turbo', 'Turbo'),
      scale('PW_FUEL_003', 'tipo de combustivel', 'Flex fuel'),
      ...(power[1] ? [scale('PW_0001', 'tecnologia de propulsao', 'Híbrido leve (MHEV)')] : []),
    ];
  const audio = key.match(/^sistema de som premium de (\d+)w (\d+) alto falantes subwoofer$/);
  if (audio)
    return [
      binary('CO_0026', 'sistema de som premium'),
      numeric('CO_0027', 'alto falantes', Number(audio[2]), 'unit'),
      numeric('CO_0029', 'subwoofer', 1, 'unit'),
      {
        key: 'potencia nominal do sistema de som',
        kind: 'numeric',
        value: Number(audio[1]),
        unit: 'W',
        expected: 'potencia do sistema de som',
      },
    ];
  const basicAudio = key.match(/^sistema de audio com (\d+) alto falantes usb e bluetooth$/);
  if (basicAudio)
    return [
      numeric('CO_0027', 'alto falantes', Number(basicAudio[1]), 'unit'),
      binary('CO_0007', 'conexao bluetooth'),
      {
        key: 'usb sem quantidade, posição ou tipo',
        kind: 'numeric',
        value: 'não informado',
        expected: 'portas usb',
      },
    ];
  const wheel = label.match(
    /^rodas?\s+em\s+liga(?:\s+leve)?\s+aro\s+(\d{2})(?:''|["″])\s+e\s+pneus?\s+(\d{3})\/(\d{2})$/iu,
  );
  if (wheel)
    return [
      binary('EX_0001', 'rodas de liga leve'),
      numeric('EX_0002', 'diametro das rodas', Number(wheel[1]), 'in'),
      {
        key: 'largura nominal do pneu',
        kind: 'numeric',
        value: Number(wheel[2]),
        unit: 'mm',
        expected: 'largura do pneu',
      },
      {
        key: 'perfil do pneu',
        kind: 'numeric',
        value: Number(wheel[3]),
        unit: '%',
        expected: 'perfil do pneu',
      },
    ];
  const airbags = key.match(
    /^(seis|sete|6|7) airbags frontais laterais (?:e )?de cortina(?: e para os joelhos do motorista)?$/,
  );
  if (airbags)
    return [
      binary('SF_0011', 'airbags frontais duplos'),
      binary('SF_0015', 'airbags de cortina'),
      ...(key.includes('joelhos do motorista')
        ? [binary('SF_0016', 'airbag de joelho para o motorista')]
        : []),
      {
        key: 'total de airbags',
        kind: 'numeric',
        value: /^(7|sete)$/.test(airbags[1]!) ? 7 : 6,
        unit: 'unit',
        expected: 'total de airbags',
      },
      {
        key: 'airbags laterais sem posição explícita',
        kind: 'binary',
        value: 'STANDARD',
        expected: 'airbags laterais',
      },
    ];
  const media = label.match(
    /^central\s+multim[ií]dia\s+(?:com tela\s+)?de\s+(\d{1,2}[,.]\d{1,2})\s*["″]$/iu,
  );
  if (media)
    return [
      numeric('CO_0019', 'central multimidia com tela', Number(media[1]!.replace(',', '.')), 'in'),
    ];
  if (/^banco eletrico para o motorista 6 posicoes$/.test(key))
    return [
      binary('IN_0008', 'banco do motorista com ajustes eletricos'),
      {
        key: 'posições de ajuste do banco do motorista',
        kind: 'numeric',
        value: 6,
        unit: 'unit',
        expected: 'posicoes de ajuste do banco',
      },
    ];
  if (key === 'banco traseiro bipartido 60 40 e rebativel')
    return [
      binary('IN_0022', 'banco traseiro bi partidos 60 40'),
      {
        key: 'rebatimento sem confirmação flat-fold',
        kind: 'binary',
        value: 'STANDARD',
        expected: 'banco traseiro rebativel',
      },
    ];
  return suggestEquipmentComponents(label).flatMap((item): ComponentProposal[] => {
    if (item.key === 'INSTRUMENT_CLUSTER_DIAGONAL' && typeof item.value === 'number')
      return [numeric('CO_0017', 'painel de instrumentos digital', item.value, 'in')];
    if (item.key === 'TRANSMISSION_GEARS' && typeof item.value === 'number')
      return [
        numeric('PW_0020', 'numero de velocidades', item.value, 'unit'),
        scale('PW_1045', 'transmissao', 'Automática (AT)'),
      ];
    return [];
  });
}

export function knownUnresolved(label: string): string | undefined {
  const key = semanticKey(label);
  if (/^comutacao automatica (?:de|dos) farois$/.test(key))
    return 'Distinguir comutação de farol alto de acendimento automático.';
  if (/^detecc?ao de trafego cruzado/.test(key))
    return 'A descrição não distingue alerta (RCTA) de intervenção (RCTB).';
  if (key === 'teto solar panoramico')
    return 'Acionamento elétrico e opção fixa ainda não foram distinguidos.';
  if (key.startsWith('wireless charger'))
    return 'O catálogo distingue carregador convencional, duplo e refrigerado.';
  if (key.startsWith('bancos com revestimento premium'))
    return 'O nome comercial não comprova o material da opção de escala.';
  return;
}

const possibleNew: ReadonlyArray<[RegExp, string, RegExp]> = [
  [
    /^reconhecimento de placas de transito(?: tsr)?$/,
    'Reconhecimento de placas de trânsito (TSR)',
    /placas? de transito|\btsr\b/,
  ],
  [
    /^sistema start stop desligamento acionamento automatico do motor$/,
    'Desligamento e acionamento automático do motor (Start&Stop)',
    /start stop|desligamento automatico do motor/,
  ],
  [
    /^pneus com tecnologia seal inside$/,
    'Tecnologia autovedante dos pneus',
    /autovedante|seal inside/,
  ],
];
export function proposedCatalogGap(
  label: string,
  catalogLabels: readonly string[],
): string | undefined {
  return possibleNew.find(
    ([test, , existing]) =>
      test.test(semanticKey(label)) &&
      !catalogLabels.some((value) => existing.test(semanticKey(value))),
  )?.[1];
}
