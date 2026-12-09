# Runify — modelo isolado de ajuste de carga
Revisão de 9 de dezembro de 2026. Código original e resultados de 15 de novembro no ZIP datado de 20261115, preservado no PDF. Este diretório corresponde ao modelo revisado, não a um deploy Rails.
## Reprodução
Com Ruby 3.3.3: `ruby run_native.rb > repeticao.json`. Com Node.js: `npm ci && node run_wasm.mjs` (sobrescreve results_reexecutados.json depois da execução). Semente 2026. Sem chamadas a APIs.
## Alterações
AdjustmentGuardrail valida o tipo antes do acesso aos campos. G16–G20 verificam número, lista, true, false e texto. G13 preserva nil. xp_daily.rb usa um calendário explícito, o cálculo diário de XpService e a ordem de atualização do job de importação. As fontes consultadas no repositório da aplicação correspondem a 8d312c61be03890d571b0afefbf01c7e08863f34. O diretório fontes_ci identifica a execução pública da suíte Rails dessa revisão. O manifesto sources/source_manifest.json e raw_extraction.txt são a procedência histórica da extração; os arquivos modificados nesta revisão são identificados pelo commit e SHA256SUMS.txt.
## Registros
results_reexecutados.json contém 83 casos, 30.000 decisões, transições, XP por sessões e XP diário. casos_83.csv e xp_diario.csv facilitam a conferência. conferencia.json compara os resultados nativos e WASI e as séries históricas preservadas. As diferenças entre runtimes se restringem a runtime e execution. O bundle Git no ZIP externo permite recuperar o commit exato com git clone modelo.bundle modelo. A simulação usa somente dados sintéticos.
