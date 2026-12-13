/** Sprint 27 verified-excerpt replay for the two exact-byte, one-page raster PDFs.
 * Transcription was independently checked at 3x rendering, by region. This is
 * cached document evidence, not OCR for unseen PDFs. Unknown bytes fail closed.
 * Codes below identify existing dictionary entries; no dictionary/alias is created.
 */
import { createHash } from 'node:crypto';
import { JEEP_SPEC_BINDINGS, type JeepSpecSnapshot } from '@compra-car/core/agents';
export const JEEP_RASTER_REVISION = 'JEEP_RASTER_V1';
export type RasterClaim = {
  ordinal: number;
  page: number;
  label: string;
  rawLabel: string;
  kind: 'numeric' | 'binary' | 'scale';
  rawValue: string;
  unit: string | null;
  sourceExcerpt: string;
  locator: string;
  targetCode: string | null;
  canonicalLabel: string | null;
  canonicalDetail: string | null;
};
type Row = [
  label: string,
  kind: RasterClaim['kind'],
  value: string,
  unit: string | null,
  excerpt: string,
  code?: string,
];
export function readJeepRasterClaims(s: JeepSpecSnapshot): readonly RasterClaim[] {
  const binding = JEEP_SPEC_BINDINGS[s.productId];
  if (
    !binding ||
    s.pdfSha256 !== binding.pdfSha256 ||
    s.mmvId !== binding.mmvId ||
    s.version !== binding.version ||
    s.modelYear !== 2027 ||
    s.mvs !== binding.mvs
  )
    throw Error('SPEC_RASTER_IDENTITY_OR_HASH_UNVERIFIED');
  const black = s.productId === 1240;
  const rows: Row[] = [
    ['Capacidade de passageiros', 'numeric', '5', 'unit', 'CAPACIDADE DE PASSAGEIROS: 5'],
    [
      'Volume do porta-malas (L)',
      'numeric',
      '476',
      'L',
      'CAPACIDADE DO PORTA-MALAS (LITROS): 476. / BANCO TRAS. REBATIDO: 1180',
      'DM_0006',
    ],
    [
      'Volume total do porta-malas com assentos traseiros rebatidos (L)',
      'numeric',
      '1180',
      'L',
      'CAPACIDADE DO PORTA-MALAS (LITROS): 476. / BANCO TRAS. REBATIDO: 1180',
      'DM_0007',
    ],
    [
      'Comprimento (mm)',
      'numeric',
      '4404',
      'mm',
      'COMPRIMENTO DO VEÍCULO (MM): 4.404 / ENTRE-EIXOS (MM): 2.636',
      'DM_0001',
    ],
    [
      'Distância entre eixos (mm)',
      'numeric',
      '2636',
      'mm',
      'COMPRIMENTO DO VEÍCULO (MM): 4.404 / ENTRE-EIXOS (MM): 2.636',
      'DM_0004',
    ],
    ['Largura (mm)', 'numeric', '1819', 'mm', 'LARGURA DO VEÍCULO (MM): 1.819', 'DM_0002'],
    [
      'Altura (mm)',
      'numeric',
      black ? '1640' : '1625',
      'mm',
      black
        ? 'ALTURA DO VEÍCULO (MM): 1.640 / ALTURA DO SOLO (MM): 204,4'
        : 'ALTURA DO VEÍCULO (MM): 1.625 / ALTURA DO SOLO (MM): 192',
      'DM_0003',
    ],
    [
      'Altura livre do solo (mm)',
      'numeric',
      black ? '204.4' : '192',
      'mm',
      black
        ? 'ALTURA DO VEÍCULO (MM): 1.640 / ALTURA DO SOLO (MM): 204,4'
        : 'ALTURA DO VEÍCULO (MM): 1.625 / ALTURA DO SOLO (MM): 192',
      'DM_0005',
    ],
    [
      'Ângulo de entrada',
      'numeric',
      '21.3',
      'degree',
      black
        ? 'ÂNGULOS DE ENTRADA / SAÍDA / RAMPA: 21,3° / 25,4° / 22°'
        : 'ÂNGULOS DE ENTRADA / SAÍDA / RAMPA: 21,3° / 31,2° / 20,9°',
    ],
    [
      'Ângulo de saída',
      'numeric',
      black ? '25.4' : '31.2',
      'degree',
      black
        ? 'ÂNGULOS DE ENTRADA / SAÍDA / RAMPA: 21,3° / 25,4° / 22°'
        : 'ÂNGULOS DE ENTRADA / SAÍDA / RAMPA: 21,3° / 31,2° / 20,9°',
    ],
    [
      'Ângulo de rampa',
      'numeric',
      black ? '22' : '20.9',
      'degree',
      black
        ? 'ÂNGULOS DE ENTRADA / SAÍDA / RAMPA: 21,3° / 25,4° / 22°'
        : 'ÂNGULOS DE ENTRADA / SAÍDA / RAMPA: 21,3° / 31,2° / 20,9°',
    ],
    [
      'Peso máximo rebocável sem freio',
      'numeric',
      '400',
      'kg',
      'PESO MÁXIMO REBOCÁVEL (REBOQUE SEM FREIO): 400 KG',
    ],
    [
      'Tanque de combustível (L)',
      'numeric',
      '55',
      'L',
      'TANQUE DE COMBUSTÍVEL (LITROS): 55',
      'OW_0006',
    ],
    [
      'Aceleração 0-100 km/h (s)',
      'numeric',
      black ? '6.3' : '9.8',
      's',
      black ? '0 A 100 KM/H EM 6,3 S' : '0 A 100 KM/H EM 9,8 S (E100)',
      'PW_0037',
    ],
    [
      'Turbo',
      'scale',
      'Turbo',
      null,
      black ? 'HURRICANE 2.0 TURBO FLEX' : 'TURBO FLEX MHEV',
      'PW_0006',
    ],
    [
      'Tipo de combustível',
      'scale',
      'Flex fuel',
      null,
      black ? 'HURRICANE 2.0 TURBO FLEX' : 'TURBO FLEX MHEV',
      'PW_FUEL_003',
    ],
    [
      'Transmissão',
      'scale',
      'Automática (AT)',
      null,
      black ? '9 MARCHAS AUTOMÁTICO' : '6 MARCHAS AUTOMÁTICO',
      'PW_1045',
    ],
    [
      'Número de velocidades',
      'numeric',
      black ? '9' : '6',
      'unit',
      black ? '9 MARCHAS AUTOMÁTICO' : '6 MARCHAS AUTOMÁTICO',
      'PW_0020',
    ],
    [
      'Potência máxima (cv)',
      'numeric',
      black ? '272' : '176',
      'cv',
      black ? 'POTÊNCIA 272 cv' : 'POTÊNCIA 176 cv',
      'PW_0011',
    ],
    [
      'Torque máximo (kgfm)',
      'numeric',
      black ? '400' : '270',
      'Nm',
      black ? 'TORQUE 400 Nm' : 'TORQUE 270 Nm',
      'PW_0012',
    ],
    [
      'Tração',
      'scale',
      black ? '4x4' : '4x2',
      null,
      black ? '4X4 COM SELETOR DE TERRENOS E HDC' : '4X2 COM TRACTION CONTROL +',
    ],
    ['Material dos bancos', 'scale', 'Premium + Suede', null, 'Revestimento Premium + Suede'],
    [
      'Rodas de liga leve',
      'binary',
      'presente',
      null,
      black
        ? 'Rodas em liga leve de 19” com pinças de freio vermelhas'
        : 'Rodas de liga leve de 19” escurecidas',
      'EX_0001',
    ],
    [
      'Diâmetro das rodas',
      'numeric',
      '19',
      'inch',
      black
        ? 'Rodas em liga leve de 19” com pinças de freio vermelhas'
        : 'Rodas de liga leve de 19” escurecidas',
      'EX_0002',
    ],
    ['Quantidade de airbags', 'numeric', '7', 'unit', '7 airbags'],
    ['Ar-condicionado', 'scale', 'Duas zonas', null, 'A/C Dualzone', 'CO_0036'],
    [
      'Adventure Intelligence + Alexa in-Vehicle',
      'scale',
      'Adventure Intelligence + Alexa',
      null,
      'Adventure Intelligence + Alexa in-Vehicle',
    ],
    [
      'Conexão multimídia (Android Auto / Carplay)',
      'scale',
      'Sem fio',
      null,
      'Apple Carplay® e Android Auto® sem fio',
      'CO_0023',
    ],
    [
      'Banco do motorista com ajustes elétricos',
      'binary',
      'presente',
      null,
      'Bancos elétricos para o motorista e passageiro',
      'IN_0008',
    ],
    [
      'Banco do passageiro com ajustes elétricos',
      'binary',
      'presente',
      null,
      'Bancos elétricos para o motorista e passageiro',
      'IN_0009',
    ],
    [
      'Carregador de celular por indução',
      'scale',
      'presente',
      null,
      'Carregador de Celular por Indução',
    ],
    [
      'Central multimídia com tela touchscreen de alta resolução',
      'numeric',
      '10.1',
      'inch',
      'Central Multimídia 10,1” com comando de voz avançado e GPS',
      'CO_0019',
    ],
    [
      'Sistema built-in de navegação GPS',
      'binary',
      'presente',
      null,
      'Central Multimídia 10,1” com comando de voz avançado e GPS',
      'CO_0024',
    ],
    [
      'Sistema de reconhecimento de voz',
      'scale',
      'avançado',
      null,
      'Central Multimídia 10,1” com comando de voz avançado e GPS',
    ],
    [
      'Alerta de tráfego cruzado traseiro (RCTA)',
      'binary',
      'presente',
      null,
      'Detecção de tráfego cruzado traseiro',
      'AD_0007',
    ],
    [
      'Faróis dianteiros em LED',
      'scale',
      'Full LED',
      null,
      'Faróis Full LED com assinatura em LED e Lanternas em LED',
      'EX_0009',
    ],
    [
      'Lanternas traseiras em LED',
      'binary',
      'presente',
      null,
      'Faróis Full LED com assinatura em LED e Lanternas em LED',
      'EX_0022',
    ],
    [
      'Assinatura em LED',
      'scale',
      'LED',
      null,
      'Faróis Full LED com assinatura em LED e Lanternas em LED',
    ],
    [
      'Assistente de monitoramento de ponto cego (BSD)',
      'binary',
      'presente',
      null,
      'Monitoramento de Pontos Cegos',
      'AD_0018',
    ],
    [
      'Tecnologias semiautônomas de nível II',
      'scale',
      'Nível II',
      null,
      'Pacote de tecnologias de condução Semiautônomas de nível II com:',
    ],
    [
      'Assistente de centralização em faixas',
      'binary',
      'presente',
      null,
      'Assistente de centralização em faixas',
    ],
    [
      'Piloto automático adaptativo (ACC)',
      'binary',
      'presente',
      null,
      'Piloto automático adaptativo com stop&go',
      'AD_0009',
    ],
    [
      'Comutação automática dos faróis',
      'binary',
      'presente',
      null,
      'Comutação automática dos faróis',
    ],
    [
      'Detector de fadiga do motorista',
      'binary',
      'presente',
      null,
      'Detector de fadiga do motorista',
    ],
    [
      'Alerta de saída de faixa de rodagem (LDW)',
      'binary',
      'presente',
      null,
      'Aviso de mudança de faixas',
      'AD_0013',
    ],
    [
      'Alerta de prevenção de colisão frontal com detecção de veículos, pedestres e ciclistas (FCW)',
      'binary',
      'presente',
      null,
      'Aviso de colisão frontal com frenagem de emergência com detecção de pedestres e ciclistas',
      'AD_0003',
    ],
    [
      'Sistema automático de frenagem de emergência (AEB)',
      'binary',
      'presente',
      null,
      'Aviso de colisão frontal com frenagem de emergência com detecção de pedestres e ciclistas',
      'AD_0004',
    ],
    [
      'Reconhecimento de placas de trânsito',
      'binary',
      'presente',
      null,
      'Reconhecimento de placas de trânsito',
    ],
    [
      'Pintura das partes plásticas da carroceria',
      'binary',
      'presente',
      null,
      'Pintura das partes plásticas da carroceria',
    ],
    [
      'Tampa do porta-malas com sensor de presença inteligente',
      'binary',
      'presente',
      null,
      'Porta-malas automático com sensor de presença',
      'EX_0042',
    ],
    [
      'Acionamento automático do porta-malas',
      'binary',
      'presente',
      null,
      'Porta-malas automático com sensor de presença',
    ],
    [
      'Painel de instrumentos digital',
      'numeric',
      '10.25',
      'inch',
      'Quadro de instrumentos Full Digital de 10,25” personalizável',
      'CO_0017',
    ],
    [
      'Espelhos retrovisores externos com rebatimento elétrico',
      'binary',
      'presente',
      null,
      'Rebatimento automático dos retrovisores externos',
      'EX_0028',
    ],
    [
      'Revestimento interno do teto preto',
      'binary',
      'presente',
      null,
      'Revestimento interno do teto preto',
    ],
    [
      'Espelho retrovisor interno eletrocrômico',
      'binary',
      'presente',
      null,
      'Retrovisor interno eletrocrômico',
      'IN_0049',
    ],
    [
      'Sensor de chuva com acionamento automático do limpador de para-brisa',
      'binary',
      'presente',
      null,
      'Sensor de chuva',
      'SF_0043',
    ],
    [
      'Sistema de som premium',
      'binary',
      'presente',
      null,
      black
        ? 'Sistema de Som Premium certificado pela Beats de 506W (8 alto-falantes + subwoofer)'
        : 'Sistema de Som Premium de 506W (8 alto-falantes + subwoofer)',
      'CO_0026',
    ],
    [
      'Potência do sistema de som',
      'numeric',
      '506',
      'W',
      'Sistema de Som Premium de 506W (8 alto-falantes + subwoofer)',
    ],
    ['Alto-falantes', 'numeric', '8', 'unit', '8 alto-falantes + subwoofer', 'CO_0027'],
    ['Subwoofer', 'numeric', '1', 'unit', '8 alto-falantes + subwoofer', 'CO_0029'],
    [
      'Teto solar',
      'scale',
      'Elétrico panorâmico',
      null,
      'Teto solar elétrico e panorâmico',
      'EX_0037',
    ],
    [
      'Portas USB A+C dianteiras e traseiras',
      'scale',
      'A+C dianteiro e traseiro',
      null,
      'USB A+C dianteiro e traseiro',
    ],
  ];
  if (black)
    rows.push(
      ['Motor à combustão', 'numeric', '2.0', 'L', 'MOTOR HURRICANE 2.0 TURBO FLEX', 'PW_0005'],
      [
        'Pinças de freio vermelhas',
        'binary',
        'presente',
        null,
        'Rodas em liga leve de 19” com pinças de freio vermelhas',
      ],
      [
        'Design esportivo com emblema 4x4',
        'binary',
        'presente',
        null,
        'Design esportivo com emblema 4x4',
      ],
      [
        'Assistente de controle de descida (HDC)',
        'binary',
        'presente',
        null,
        'HDC – Controle eletrônico para descidas off-road',
        'SF_0024',
      ],
      ['Performance Pages', 'binary', 'presente', null, 'Performance Pages'],
      [
        'Pneus com tecnologia autovedante',
        'binary',
        'presente',
        null,
        'Pneus com tecnologia autovedante',
      ],
      ['Seletor de terrenos', 'binary', 'presente', null, 'Seletor de terrenos'],
      ['Tomada 127 V', 'binary', 'presente', null, 'Tomada 127 V'],
    );
  else
    rows.push(
      [
        'Tecnologia de propulsão',
        'scale',
        'Híbrido leve (MHEV)',
        null,
        'MOTOR TURBO FLEX MHEV',
        'PW_0001',
      ],
      [
        'Assistente inteligente de estacionamento (Park Assist)',
        'binary',
        'presente',
        null,
        'Park Assist + sensor dianteiro',
        'SF_0033',
      ],
      [
        'Sensores de estacionamento dianteiros',
        'binary',
        'presente',
        null,
        'Park Assist + sensor dianteiro',
        'SF_0031',
      ],
      ['Rodas escurecidas', 'binary', 'presente', null, 'Rodas de liga leve de 19” escurecidas'],
      [
        'Bancos com revestimento premium',
        'binary',
        'presente',
        null,
        'Bancos com revestimento premium',
      ],
      ['Teto pintado de preto', 'binary', 'presente', null, 'Teto pintado de preto'],
    );
  return rows.map(([label, kind, rawValue, unit, sourceExcerpt, targetCode], i) => ({
    ordinal: i + 1,
    page: 1,
    label,
    rawLabel: label,
    kind,
    rawValue,
    unit,
    sourceExcerpt,
    locator:
      'page:1:region:' +
      (i < 14 ? 'technical-table' : i < 21 ? 'powertrain-band' : 'standard-equipment') +
      ':claim:' +
      (i + 1),
    targetCode: targetCode ?? null,
    canonicalLabel: targetCode ? label : null,
    canonicalDetail: targetCode && kind === 'scale' ? rawValue : null,
  }));
}
export const rasterClaimsHash = (claims: readonly RasterClaim[]) =>
  createHash('sha256').update(JSON.stringify(claims)).digest('hex');
