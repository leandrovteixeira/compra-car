import { readJeepSpecSnapshot, type JeepSpecProduct } from '@compra-car/core/agents';
export function jeepSpecFixture(productId: JeepSpecProduct = 1240) {
  const row =
    productId === 1240
      ? {
          mvsCode: '6751LZ1',
          versionName: 'COMPASS BLACKHAWK HURRICANE FLEX 2027',
          year: '2027',
          price: '278990',
          aemDescription: 'Motor Turbo Hurricane Flex, transmissão de 9 marchas.',
          featureLeft: 'Motor 2.0 Turbo Flex 4x4 com 272 cv',
          featureCenter: 'Teto Solar Panorâmico',
          featureRight: 'Tração 4x4',
          sheetDownloadFile:
            '/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/blackhawk-hurricane-flex-my27.pdf',
        }
      : {
          mvsCode: '675CJ01',
          versionName: 'COMPASS SERIE S MHEV 2027',
          year: '2027',
          price: '233990',
          aemDescription: 'potência de 176 cv',
          featureLeft: 'Rodas de 19”',
          featureCenter: 'Tecnologias Semiautônomas de Nível II',
          featureRight: 'Motor Turbo Flex MHEV',
          sheetDownloadFile:
            '/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/serie-s-mhev-my27.pdf',
        };
  const html = (rows: unknown[]) =>
    '<div versions-data="' + JSON.stringify(rows).replaceAll('"', '&#34;') + '"></div>';
  return { row, html, snapshot: readJeepSpecSnapshot(html([row]), productId) };
}
