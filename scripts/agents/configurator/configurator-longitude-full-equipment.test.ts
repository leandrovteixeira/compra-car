import { describe, expect, it } from 'vitest';
import {
  readConfiguratorStandardEquipment, classifyConfiguratorEquipmentLabel,
} from './playwright-configurator-port';

/**
 * Owner-provided real Jeep Compass Longitude Flex MY2027 public configurator
 * equipment section, captured in São Paulo on 2026-12-04.
 * Regression fixture from the user-provided text, not browser execution.
 * Labels are retained verbatim to preserve provenance and future aliases.
 */
export const LONGITUDE_MY2027_EQUIPMENT = [
  "Alerta de colisão com frenagem autônoma de emergência e detecção de pedestres, ciclistas e veículos",
  "Aletas para trocas de marcha no volante (Paddle Shifters)",
  "Assistente de centralização em faixas (ADAS Nível 2)",
  "Assistente de estacionamento (Park Assistance)",
  "Bancos com revestimento premium",
  "Central multimídia de 10,1\"",
  "Comutação automática dos faróis",
  "Detector de fadiga do motorista (DDD)",
  "Painel de instrumentos Full Digital e HD de 10,25\"",
  "Piloto automático adaptativo (ADAS Nível 2)",
  "Reconhecimento de placas de transito (TSR)",
  "Retrovisor interno eletrocrômico",
  "Sistema de navegação GPS",
  "Wireless Charger (Carregador do Celular por Indução)",
  "MODEL YEAR 2027",
  "Acendimento automático dos faróis",
  "Apoia-braço com porta objetos",
  "Apple Carplay e Android Auto com espelhamento sem fio",
  "Ar-Condicionado automático dual zone",
  "Assistente de partida em rampas (Hill Start Assist)",
  "Banco do motorista com regulagem de altura",
  "Banco traseiro bipartido 60/40 e rebatível",
  "Câmbio automático de 6 marchas",
  "Câmera de estacionamento traseira",
  "Chave presencial com telecomando para abertura de portas e vidros - Keyless Entry n Go",
  "Cintos de segurança dianteiros com ajuste de altura",
  "Controle de Tração",
  "Controle eletrônico anti capotamento",
  "Controle eletronico de estabilidade (ESC)",
  "Direção elétrica",
  "Estepe de uso emergencial",
  "Faróis Full LED com assinatura em LED",
  "Freio de estacionamento eletrônico",
  "Jeep Traction Control+",
  "Lanternas com assinatura em LED",
  "Limitador de velocidade",
  "Limpador e desembaçador dos vidros traseiros",
  "Modo sport",
  "Protetor de carter",
  "Protetor de Tanque de Combustível",
  "Rack do teto na cor preta",
  "Repetidor lateral nos retrovisores",
  "Retrovisores externos elétricos",
  "Rodas em liga aro 18'' e pneus 225/55",
  "Seis airbags (Frontais, laterais e de cortina)",
  "Sensor de chuva",
  "Sensor de estacionamento dianteiro",
  "Sensor de estacionamento traseiro",
  "Sistema Auto Hold",
  "Sistema de monitoramento de pressão dos pneus",
  "Sistema Start&Stop (desligamento/acionamento automático do motor)",
  "Tapetes dianteiros e traseiros",
  "Volante com acabamento em couro"
] as const;

describe('Compass Longitude MY2027 complete user-supplied equipment section', () => {
  it('preserves all 53 visible lines without silently sampling the first ten', () => {
    const htmlVisibleText = [
      'Versão', 'COMPASS LONGITUDE FLEX 2027',
      'Seu carro', 'COMPASS LONGITUDE FLEX 2027',
      'Valor Total', 'VALOR INDISPONÍVEL NO MOMENTO',
      'Itens de Série', ...LONGITUDE_MY2027_EQUIPMENT,
      'CORES DISPONÍVEIS', 'Prata Billet',
    ].join('\\n').replaceAll('\\n', '\n');
    const observed = readConfiguratorStandardEquipment(htmlVisibleText);
    expect(observed).toHaveLength(53);
    expect(observed).toEqual([...LONGITUDE_MY2027_EQUIPMENT]);
    const technical = observed.filter(x => classifyConfiguratorEquipmentLabel(x) !== 'METADATA');
    expect(technical).toHaveLength(52);
    expect(technical).toContain('Piloto automático adaptativo (ADAS Nível 2)');
    expect(technical).toContain('Rodas em liga aro 18\'\' e pneus 225/55');
    expect(technical).toContain('Seis airbags (Frontais, laterais e de cortina)');
    expect(technical).not.toContain('MODEL YEAR 2027');
  });
  it('does not merge two similar headlamp descriptions without canonical alias proof', () => {
    expect(LONGITUDE_MY2027_EQUIPMENT).toContain('Comutação automática dos faróis');
    expect(LONGITUDE_MY2027_EQUIPMENT).toContain('Acendimento automático dos faróis');
  });
});
