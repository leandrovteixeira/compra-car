import { readFile, writeFile } from 'node:fs/promises';
import { preparePlannerM3Frame } from '@compra-car/adapter-supabase/planner-v2-shadow';

const args = process.argv.slice(2);
if (args.length !== 4 || args[0] !== '--input' || args[2] !== '--output')
  throw Error('Usage: --input SNAPSHOT --output FRAME');
const frame = preparePlannerM3Frame(JSON.parse(await readFile(args[1]!, 'utf8')));
await writeFile(args[3]!, JSON.stringify(frame, null, 2) + '\n');
console.log(
  JSON.stringify({ metadata: frame.metadata, summary: frame.summary }, (key, value) =>
    key === 'frontier' ? `[${value.length} entity revisions]` : value,
  ),
);
