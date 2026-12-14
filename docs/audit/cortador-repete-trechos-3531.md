# #3531 — cortador repete trechos e TXT do Windows perde acento (09/12/2026)

PR 1 de 3 da frente "leitura de materiais da base do agente" (os outros: #1431 PR 2, formatos por estrutura; PR 3,
regra do Revisor e tela).

## Defeito

Conta 24, material 42 (site `https://rodrigovictor.ai`): 601 trechos para ~15 mil caracteres de texto visível.
Cadeia: `Link#visible_text` grudava os blocos → `ChunkProfile` dava `:faq` → `question_split` fazia uma "pergunta" de
~970 caracteres → virava cabeçalho herdado sem teto → em `split_long_unit` a janela caía a 20 e o cursor andava 1
caractere por volta.

## Decisões

- Pergunta de FAQ só é cabeçalho até `min(240, max/3)` caracteres. Acima disso abre seção sem título herdado: a
  pergunta fica no mesmo trecho da resposta, sem vazar para a pergunta anterior.
- Janela mínima de metade do teto; cada volta anda pelo menos metade do trecho emitido (título + janela), e a
  fronteira natural só vale a partir daí. Na janela de corpo longo o total fica perto de 2x o corpo.
- A janela deslizante saiu para `Chunker::Janela` (arquivo próprio), para a classe caber no `Metrics/ClassLength`
  (175) em vez de espremer linhas.
- Site: blocos do HTML viram parágrafos pela árvore do Nokogiri (`<br>` = quebra de linha, células com " | ",
  `<pre>` preserva as linhas, `<title>` separado). Menu, cabeçalho e rodapé continuam fora. Só página HTML passa por isso: link para texto,
  JSON ou XML segue como antes, com as quebras de linha do arquivo.
- TXT/MD: linha fora de UTF-8 é lida como Windows-1252 (por linha, para um byte solto não estragar o arquivo).
- O teto da pergunta depende do perfil: 233 no faq (o Ingestor sempre passa `source_type`); sem `source_type` o teto
  cai a 200.
- Limite conhecido: o cabeçalho herdado continua prefixado em cada trecho curto da seção (desenho P1.1b), então um
  material com muitos parágrafos curtos sob o mesmo título pode passar de 2x. É linear, não laço.

## Validação

- rspec só na CI (proibido no M2/M4). Sem Ruby 3.4 nesta máquina: os casos dos specs novos e dos antigos que tocam
  janela e cabeçalho foram repetidos num simulador em Ruby 2.6 com o código do repo.
- Site real (HTML salvo da página): antes 601 trechos, média 942 caracteres (~38x o texto); depois 137 trechos,
  média 130, soma 1,23x o texto, maior trecho 700.
- 3.000 entradas aleatórias × 4 formatos: pior razão saída/entrada antes 5,29x; depois 2,12x (seção curta com
  cabeçalho herdado).
