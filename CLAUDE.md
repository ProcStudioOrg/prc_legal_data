# prc_legal_data

<!-- MANDATORY-BLOCK:START (same text in every repository; reading it is mandatory) -->
## RATIONAL -> THE WORK COMES LINEAR, AGENTS or STRAIGHT PROMPTS FROM USER
< HARD GATE : IMPORTANT >

Work will come from LINEAR or AGENTS, or cards or directly from user prompts. This will be the rational of the work. If it's directly from user, no need to create new cards or issues. This is straight prompt from user. What you will need to do only is follow the git rules and additionaly ALWAYS save the rational at ./agents/rationals this will help during review and other users to understand the rules of the business, this will include the first prompts in witch the rational will be clear and the decisions made along with the original session. This will be the guidelines for code review follow the business rules prompted directly by the user.

< /HARD GATE >

## FFD, MF and SSH
Reading this section is mandatory.

**FFD - Full Fucker Dashboard**: the system that manages all the others. It is where ProcStudio is connected to the important business metrics, where Google and YouTube are connected, where the content is created. Practically everything that is needed lives here. Every computer (macmini, macbook, debian, debian2) needs practically unlimited access to the FFD. It lives on a home NAS server.

**MF - MasterFucker**: the user's personal clone, which manages Google, email, passwords, tokens and API keys. Anything you need in order to execute, you can ask it and it can answer. Need a Google login? It solves it. Need a specific screenshot? Need a search? It holds the SERPAI and Perplexity keys.

**SSH**: every machine needs access to every other one, to share resources. The macMini disk is full? Move it to debian2. debian2 is out of memory? Move it to debian. ProcStudio needs CI? Move it to debian. There are also h1 and h2 (see MasterFucker), which are our servers: H1 is the one that runs the code review, for example.

## Mandatory reading
- `CLAUDE-GIT.md` -> git rules, the same in every repository.
- `CLAUDE-LINEAR-ISSUES.md` -> Linear cards, the same in every repository.
- `agents/Reviewer_Agent.md` -> what the code review of this repository checks.
- `agents/Merger_Agent.md` -> how a reviewed PR gets merged.
<!-- MANDATORY-BLOCK:END -->

## Tarefas no terminal (piloto)

Leia [CLAUDE-TAREFAS.md](CLAUDE-TAREFAS.md) para usar `./agents/backlog` e consultar o histórico PRC. O Linear continua oficial até o corte coordenado; não execute as duas filas em paralelo.

## Repo facts
- Repository: `ProcStudioOrg/prc_legal_data`
- Base branch (`<base>`): `main`
- Promotion branch (`<promotion>`): none
- Linear team: `PRC`
- Stack: Ruby 3.4.7, Rails 8.1 API-only, PostgreSQL, Solid Queue inside Puma, Redis (DJEN rate limiter), RSpec, RuboCop omakase.
- Install: `bundle install && bin/rails db:test:prepare`
- Validation:
    - bundle exec rspec --format progress   (at least the specs of the touched files)
    - bundle exec rubocop <changed files>   (legacy offences are frozen in `.rubocop_todo.yml`; only new ones count)
    - bin/brakeman --no-pager -q   (not in CI; run it when controllers, params or SQL change)
- Deploy: CI success on `main` deploys by itself to the VPS and RUNS MIGRATIONS automatically, with no rollback step. Merging is deploying.
- Merger deploys: no (the pipeline does it on merge)
- Rationales: `agents/rationals/` (one file per piece of work: `<YYYY-MM-DD>-<slug>.md`)

Rails 8, API-only. Registro de advogados (OAB), sociedades e monitoramento DJEN.

## Regras de negócio

- **Principal x suplementar**: um advogado pode ter várias inscrições OAB, todas apontando para um único `principal_lawyer`. Qualquer OAB do cluster resolve para o principal — nunca trate uma suplementar como pessoa separada.
- **Auth**: toda rota exige `X-API-KEY`, exceto `/api/v1/version` e `/up`. Key `admin` escreve; `read` só GET.
- **DJEN**: um monitoramento por pessoa, sempre no principal. `POST /djen/monitorings` é idempotente e é a **exceção à regra de auth** — qualquer key ativa pode ativar (o ProcStudio só tem key `read`, uma por ambiente). Cada key que ativa vira assinante (`djen_monitoring_subscribers`); `DELETE` com key `read` tira só a assinatura dela e o monitoramento pausa quando não sobra assinante (um consumidor nunca pausa o de outro); key que não assina recebe 403; `admin` pausa direto. Monitoramento sem assinantes (anterior a 17/10/2026) lê os assinantes do `api_logs` (POSTs 200/201). A base raspada é informativa: OAB válida fora dela (scraper atrasado) é monitorada pela própria OAB (`djen_monitorings.oab_id`, sem `lawyer_id`) e continua sendo esse o monitoramento quando o scraper alcançar; religar ao `Lawyer` é decisão pendente (PRC-1202).
- **Consultas ao CNA (`cna_lookups`)**: registro único de quem consultou cada inscrição (UF + número) no CNA, para os celulares do `prc_oab` (gap aqui no debian, novas no debian2, e os próximos) não repetirem trabalho. Poucas requisições por desenho: cada celular reserva **um lote por dia** (`POST /cna_lookups/lease`) e devolve os resultados **em lote** (`POST /cna_lookups/report`). A reserva vence sozinha (padrão 14 h). `found` e `not_found` são definitivos; `found` nunca é rebaixado; `failed` libera o número. Advogado com `cna_scraped_at` também conta como feito. A frente das novas (acima do teto) não reporta ausência: o número pode ser emitido depois.
- Mensagens de erro voltam em pt-BR.

## DJEN
- Issue de cancelamento: Não é tão preocupante não saber os cancelamentos. A janela da varredura diária é de **15 dias** (`SweepLawyerJob::DAILY_WINDOW_DAYS`); cancelamentos fora dela são risco aceito — raramente ocorrem, não há riscos a partir deste ponto.
- **Entrega multi-destino**: cada comunicação vai para TODOS os ProcStudios de `PROCSTUDIO_DESTINATIONS` (`base_url|token,...`; legado: `PROCSTUDIO_BASE_URL` + `INTEGRATION_DJEN_TOKEN`), com carimbo por destino em `djen_deliveries` (`DjenDelivery`). "Pendente" é sempre em relação a um destino (`pending_push_to`). Destino novo recebe o ledger inteiro na próxima varredura — `rake djen:deliveries:mark_delivered[url]` evita isso; `rake djen:deliveries:reset[url,OAB]` força o reenvio de um advogado. Um destino fora do ar não segura os outros (o erro sobe depois de entregar aos saudáveis).
- **Entrega multi-advogado**: uma comunicação que cita 2+ advogados monitorados vira uma linha no ledger **por monitoramento** (unique `[djen_monitoring_id, djen_id]`) e é enviada uma vez no lote de cada `advogado_monitorado`. Dedupe/atribuição por time é responsabilidade do ProcStudio (usar o array `advogados` do payload).

## Versionamento (obrigatório)

Toda PR que muda o comportamento público da API adiciona uma entrada no topo de `config/changelog.yml` (`version`, `date` dd/mm/yyyy, `note` em pt-BR, `pr`). Minor para endpoint/campo novo, major para quebra. O commit SHA vem do deploy — não mexer.

## Arquivos centrais

- `config/routes.rb` — superfície da API
- `app/controllers/concerns/api_authentication.rb` — auth, roles, ApiLog
- `app/models/lawyer.rb` — cluster principal/suplementar
- `app/services/djen/` — client, sweep, push para o ProcStudio
- `infra/deploy.sh` — deploy + stamp do REVISION

## TODO
- **Etiquetas cross-repo**: contrato atualizado em `prc_djean/PROMPT-endpoint-intimacoes.md` (campo `etiquetas` + semântica de "nova" com `ativo=false`). Falta o lado ProcStudio: `Djen::IngestBatchService::CAMPOS_INTIMACAO` descarta `etiquetas` hoje — persistir (coluna/migração) e exibir como badges.
- **DELETE /djen/monitorings vs key read**: resolvido em 17/10/2026 (assinatura por key, ver regra DJEN). HML e produção usam keys `read` distintas — nunca compartilhar a key entre ambientes, senão o desligar de um pausa o outro.
- **GET /api/v1/djen/monitorings (index)**: listar OABs ativas da key, para o job de reconciliação do ProcStudio (handoff 2026-07-13, questão 4).
- **Dedupe por time no ProcStudio**: `djen_intimacoes` tem unique global em `djen_id`; precisa ser por time (`[team_id, djen_id]`) e marcar todos os advogados do time citados via array `advogados` — hoje a intimação fica com o primeiro advogado entregue e some para o segundo.

