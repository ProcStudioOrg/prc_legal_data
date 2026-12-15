# Registro compartilhado das consultas ao CNA

Pedido direto do Bruno em 07/12/2026, sobre o `prc_oab`:

> temos um duplo scraper: um que está no debian2 que é para as oabs novas; o outro está nesta
> máquina, que é para pegar o gap que temos, atualmente estamos no Paraná, mas logo vamos rotacionar
> para outro estado; assim temos que ponderar as duas coisas para não ter "retrabalhos", como podemos fazer?

Escolheu o legal_data como fonte da verdade ("Vamos no legal data que temos acesso a API, só precisamos
criar uma forma de identificar tudo isso") e acrescentou:

> não faz sentido requerer toda a vez para o legal_data, tem que ser algo com menos requisições

## O que motivou

Cada máquina decidia o que consultar olhando só a própria pasta `results_app/`. Em 07/12 o debian2
tinha 37 fichas do PR dentro da faixa do gap (132728–138358), vindas da lista de pendentes do legal_data
em 03/11; 15 já tinham sido consultadas de novo pelo Motorola e 22 ainda seriam. O risco cresce com a
rotação de UF, com o celular extra prometido e com recálculo de tetos numa máquina só. A cota é de 125
fichas por dia útil por celular: cada repetição é uma ficha a menos.

## Decisões

- Tabela `cna_lookups`, uma linha por UF + número: `leased`, `found`, `not_found`, `failed`, com o
  `worker` (celular/máquina) e a `front` (gap, newest, pending, backfill).
- Poucas requisições: reserva de **lote** (até 1.000 números) uma vez por dia e envio de resultados em
  **lote** (até 2.000). Nada por consulta.
- A reserva vence sozinha (padrão 14 h, máximo 72 h): celular que cai devolve os números sem ação manual.
- Advogado com `cna_scraped_at` conta como feito, para cobrir importações anteriores ao registro.
- `found` nunca é rebaixado por um `not_found`/`failed` posterior. Atualizar fichas antigas (sociedades
  mudam) fica para depois, como regra própria.
- Abaixo do teto, `not_found` é definitivo. A frente das novas não reporta ausência (o número pode ser
  emitido depois); só reporta o que encontrou.
- Escrita exige key `admin` (as máquinas já usam uma para `sync_newest.py`); o resumo aceita `read`.
- Concorrência: `pg_advisory_xact_lock` por UF dentro da transação de reserva e de resultado.

## Fora deste PR

O lado dos scrapers (`prc_oab`): reservar o lote do dia, pular o que já foi feito ou está com outro
celular, guardar os resultados num arquivo local e mandar em lote, e a carga inicial das ~3 mil fichas
já coletadas nas duas máquinas. Vai em PR própria no `prc_oab`, que depende desta estar no ar.

## QA

Local: spec nova 10/10; suíte completa 480 exemplos, 0 falhas; rubocop limpo nos arquivos novos;
brakeman sem alertas. `db/schema.rb` recebeu só a tabela nova (o banco local re-dumpava outras coisas).
