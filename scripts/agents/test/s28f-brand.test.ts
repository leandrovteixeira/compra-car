import { expect, it } from 'vitest';
import { compatibleVolkswagenLabel, matchesFipeBrand } from '../s28f-brand';
it.each(['vw', 'volkswagen'])('resolves %s without broadening the FIPE scope', (brand) => {
  for (const label of ['vw', 'volkswagen', 'vw volkswagen'])
    expect(matchesFipeBrand(brand, label)).toBe(true);
  for (const label of ['vw trucks', 'volkswagen caminhões', 'volvo', 'volkswagen group'])
    expect(matchesFipeBrand(brand, label)).toBe(false);
});
it('retains other brands', () => expect(matchesFipeBrand('ford', 'ford motor')).toBe(true));

const pilot: [string, string, string, string, boolean][] = [
  ['Tera', 'Tera Comfort', '170 TSI', 'Tera 1.0 170 TSI Flex 12V 5p Mec.', false],
  ['Tera', 'Tera Comfort', '170 TSI', 'Tera 1.0 MPI Flex 12V 5p Mec.', false],
  ['Tera', 'Tera Comfort', '170 TSI', 'Tera Comfort 1.0 170 TSI Flex 12V 5p Aut', true],
  ['Tera', 'Tera Comfort', '170 TSI', 'Tera Comfort 1.0 200 TSI 12V 5p Aut', false],
  ['Tera', 'Tera Comfort', '170 TSI', 'Tera High 1.0 170 TSI Flex 12V 5p Aut', false],
  ['Tera', 'Tera Comfort', '170 TSI', 'Tera High 1.0 200 TSI 12V 5p Aut', false],
  ['Tera', 'Tera High', '170 TSI', 'Tera High 1.0 170 TSI Flex 12V 5p Aut', true],
  ['Tera', 'Tera High', '170 TSI', 'Tera High 1.0 200 TSI 12V 5p Aut', false],
  ['Taos', 'Comfortline 250 TSI', '250 TSI', 'TAOS Comfortline 1.4 250 TSI Flex Aut.', true],
  ['Taos', 'Comfortline 250 TSI', '250 TSI', 'TAOS Highline 1.4 250 TSI Flex Aut.', false],
  ['Taos', 'Comfortline 250 TSI', '250 TSI', 'TAOS Launching Ed. 1.4 250 TSI Flex Aut.', false],
  ['Taos', 'Highline 250 TSI', '250 TSI', 'TAOS Comfortline 1.4 250 TSI Flex Aut.', false],
  ['Taos', 'Highline 250 TSI', '250 TSI', 'TAOS Highline 1.4 250 TSI Flex Aut.', true],
  ['Taos', 'Highline 250 TSI', '250 TSI', 'TAOS Launching Ed. 1.4 250 TSI Flex Aut.', false],
  ['Tiguan', 'R-Line 350 TSI', '350 TSI', 'TIGUAN Allspac R-Line 350 TSI 2.0 4x4', false],
  ['Tiguan', 'R-Line 350 TSI', '350 TSI', 'TIGUAN R-Line 2.0 350 TSI 4Motion Aut.', true],
  ['Nivus', 'Sense 200 TSI', '200 TSI', 'Nivus Sense 1.0 200 TSI Flex Aut.', true],
  ['Nivus', 'Comfortline 200 TSI', '200 TSI', 'Nivus Comfortline 1.0 200 TSI Flex Aut.', true],
  ['Nivus', 'Comfortline 200 TSI', '200 TSI', 'Nivus Highline 1.0 200 TSI Flex Aut.', false],
  ['Nivus', 'Comfortline 200 TSI', '200 TSI', 'Nivus Launching Ed. 1.0 200 TSI Flex Aut', false],
  ['Nivus', 'Highline 200 TSI', '200 TSI', 'Nivus Comfortline 1.0 200 TSI Flex Aut.', false],
  ['Nivus', 'Highline 200 TSI', '200 TSI', 'Nivus Highline 1.0 200 TSI Flex Aut.', true],
  ['Nivus', 'Highline 200 TSI', '200 TSI', 'Nivus Launching Ed. 1.0 200 TSI Flex Aut', false],
  ['Nivus', 'GTS 250 TSI', '250 TSI', 'Nivus GTS 1.4 250 TSI Flex Aut.', true],
];
it.each(pilot)('%s %s %s versus %s', (model, version, engine, label, ok) =>
  expect(compatibleVolkswagenLabel(model, version, engine, label)).toBe(ok),
);
