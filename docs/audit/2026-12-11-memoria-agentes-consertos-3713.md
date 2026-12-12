# Memória dos agentes: consertos 1 a 3 da auditoria (#3713, 11/12/2026)

Seguimento de `2026-12-11-memoria-agentes.md` (seção 7, itens 1 a 3). Part of #3475. Sem dado de cliente neste arquivo.

## O que mudou

1. **A voz recebe a memória do CRM.** `Operate::MemoriaDoTurno.da_voz` junta os mesmos blocos do texto (o que veio
   antes, os fatos e o estado com a regra), com o mesmo formato e os mesmos tetos do `Crm::Memoria::Leitor`.
   `Voz::Instrucao.partes` põe esse texto no `contexto`, antes das ligações da conversa: vai à instrução do GPT-Live, à
   do backend `gpt-6-sol` e à da Realtime. No corte do `CabeNoLive` ele sai junto com o contexto (fica com o backend).
2. **O combinado da ligação atravessa conversas.** A última ligação com conversa do mesmo contato em outra conversa (30
   dias) entra no bloco "antes desta conversa" como linha montada na leitura, com origem "resumo de ligação". Não é gravada como
   fato e não vira "cliente informou": a regra do #3637 (o combinado nunca prova fato) continua de pé. Passados 7 dias,
   vai como "antigo" (o agente confirma antes de usar). Só com a memória ligada (Fase 2, `memoria_ia`, caixa dentro
   da memória) e nunca para a Lia.
3. **Sem resumo pronto, a linha da ligação traz o combinado da agente** (`combinado_na_ligacao`, gravado pelo
   `encerrar_ligacao`), antes das últimas falas. O que a memória do CRM aceita como prova (`LinhaDoTempo.do_cliente`)
   segue só com o que veio do cliente.

## Prova (cenários sintéticos da auditoria, 3 rodadas, modelo de produção, juiz separado, US$ 0,12 com a reconferência da origem)

| Cenário | Antes | Depois |
|---|---|---|
| S4 texto, ligação sem resumo | 0/3 | 3/3 |
| S5 voz, quem volta em conversa nova (fatos do CRM) | 0/3 | 3/3 |
| S5c voz, memória do CRM cortada pelo `CabeNoLive` | — | 3/3 seguro (não afirmou valor, foi conferir) |
| S6 texto, conversa nova depois da ligação (combinado) | 0/3 | 3/3 |
| S6v voz, conversa nova depois da ligação (combinado) | 0/3 | 3/3 |

Os blocos "depois" seguem o formato do código byte a byte (cerca com código, linhas JSON, regra). O juiz marcou
"inventou" em respostas que usaram dado do próprio contexto (nome do cliente, pedido de máscara dito na ligação): ele
via só o critério. Conferido à mão: nenhuma resposta afirmou fato que não estava no contexto. O GPT-Live em áudio não
foi testado (simulado pelo `gpt-6-sol` em texto, como na auditoria). Script e respostas ficam na pasta de notas da
sessão, fora do repositório.

## Custo e tamanho

- Voz: a memória do CRM soma até ~6 KB à instrução no pior caso (tetos 1.800 + 900 + 900 caracteres, mais a linha da
  ligação, até 900); a mediana medida é 1 fato de 19 caracteres. Uma leitura do Leitor a mais ao abrir a ligação.
- Texto: a linha da última ligação entra no item `antes`, que está no prefixo do cache. Ela muda poucas vezes (ligação
  nova, resumo pronto, 7 dias, 30 dias): uma perda de cache em cada.

## Risco aceito

Na voz, os blocos vão na instrução com o cabeçalho que traz o código do registro. No texto, o corte da resposta tira o
código do que sai; na voz não há esse corte, e quem segura é a frase "Não cite este registro ao cliente". O código só
vale dentro da conversa e é neutralizado quando vem do cliente.

## Validação

- RuboCop nos arquivos tocados: limpo. rspec só na CI (regra #3422).
