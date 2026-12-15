# Piloto de tarefas no terminal — prc_legal_data

## Pedido e objetivo

Origem: pedido direto do usuário, encaminhado pela coordenação desta sessão. O usuário quer acesso nativo às tarefas a partir dos repositórios e instruções coerentes para humanos e agentes, com o NAS como base central. A autorização desta etapa é preparar o piloto nos satélites que já usam Linear, sem declarar o corte oficial.

## Decisões

- Projeto principal: `procstudio`. `.tarefas-project` e `agents/backlog` usam a mesma seleção.
- Os cards históricos `PRC-N` continuam em `procstudio`, inclusive quando o projeto principal é separado. Nenhum card é movido ou repartido.
- Linear continua oficial. Não há processamento de duas filas, espelhamento automático nem reconfiguração de runners, n8n ou reporters.
- Um cliente local acessa a base central por SSH; não existe cópia local gravável dos cards.
- Os guias novos não contêm endpoints privados, credenciais ou conteúdo real de cards, inclusive nos repositórios públicos.
- O wrapper apenas valida a presença do comando e encaminha os argumentos sem reinterpretá-los; o cliente mantém o resultado e código de saída.

## Revisão, versão e validação

O Merger deve revisar o racional, os arquivos alterados e a evidência do wrapper antes de integrar. A regra de revisão em contexto separado permanece. A entrega inclui branch publicada e PR para revisão; o autor não faz merge nem deploy.

README e Reviewer exigem config/changelog.yml para mudança pública da API. A integração interna de instruções não muda a API; REVISION e changelog público permanecem intactos.

Validação local PASS: sintaxe POSIX sh, comando ausente com saída 127, preservação literal de argumentos e código de saída, seleção de projeto, links locais, diff sem erros de whitespace e conteúdo novo sem segredos ou endpoints privados. A leitura JSON real pelo wrapper passou; somente contagens foram exibidas na sessão, sem conteúdo dos cards. Testes de aplicação não são usados para atribuir cobertura ao wrapper. HML é N/A para estes arquivos de instrução e comando local; deploy e corte operacional não fazem parte desta etapa.
