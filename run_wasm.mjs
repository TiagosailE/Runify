import fs from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import {DefaultRubyVM} from './node_modules/@ruby/wasm-wasi/dist/esm/node.js';
const root=path.dirname(fileURLToPath(import.meta.url));
const startedUtc=new Date().toISOString();
const wasm=await WebAssembly.compile(await fs.readFile(path.join(root,'node_modules/@ruby/3.3-wasm-wasi/dist/ruby+stdlib.wasm')));
const {vm}=await DefaultRubyVM(wasm);
const files=["test_adapters.rb","historical_method.rb","sources/appendix/training_load_rules.rb","sources/appendix/adjustment_guardrail.rb","sources/appendix/weekly_volume_cap.rb","sources/appendix/simulacao_excerpt.rb","sources/repository/app/services/ai_adjustment_service.rb","sources/repository/app/services/xp_service.rb","sources/repository/app/models/squad_member.rb","sources/repository/app/models/squad.rb","core_tests.rb","extended_tests.rb","xp_daily.rb"];
for(const file of files)vm.eval(await fs.readFile(path.join(root,file),'utf8'));
const result=JSON.parse(vm.eval('JSON.generate($artifact)').toString());
result.execution={started_utc:startedUtc,finished_utc:new Date().toISOString(),node_version:process.version,runner:'run_wasm.mjs',seed:2026};
await fs.writeFile(path.join(root,'results_reexecutados.json'),JSON.stringify(result));
console.log(JSON.stringify({runtime:result.runtime,summary:result.summary,weekly:result.weekly_summary},null,2));
process.exitCode=result.summary.failed || result.summary.fault_out_of_range || result.summary.table02_cells_matched!==21 ? 1 : 0;

