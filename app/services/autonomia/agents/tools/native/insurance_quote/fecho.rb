# O QUE A COTAÇÃO ENTREGA — E O QUE ELA AFIRMA — QUANDO A EXECUÇÃO ACABA SEM FECHAR (entregas 4 e 8).
#
# Três respostas ao `Tools::Encerramento`, e nenhuma delas é do motor: o que ainda vale entregar, se
# o cliente já tem RESULTADO em mãos e se SOBROU alguma coisa. As duas últimas decidem entre a frase
# parcial e o silêncio, e só a ferramenta sabe respondê-las — `delivered_count` conta qualquer item
# aceito para publicação, inclusive a pergunta pelo dado que falta.
#
# TODAS AS TRÊS DECIDEM PELO ACEITE, NUNCA PELA EMISSÃO. São coisas diferentes, e o handle só
# conhece a segunda: `deliver` roda ANTES de `record_attempt!`, então uma entrega RECUSADA avança o
# handle com os códigos das ofertas sem que publicação nenhuma tenha sido assumida. Com a pergunta
# feita ao handle, o cliente que não recebeu preço nenhum lia "os preços acima são os que chegaram"
# — sem nada acima — e o motor ainda pedia ao portal um comparativo para ninguém.
#
# E A PERGUNTA TAMBÉM NÃO É PELA MENSAGEM. Ela foi, na rodada 2, e criou o defeito simétrico: a
# publicação ADIADA (a cadeia de entrega humanizada do turno em curso, até 90 s) é aceita e ainda
# não é mensagem. Nessa janela — que é o caminho NORMAL, não uma avaria — o fecho lia "nenhum preço
# chegou", não pedia o comparativo e não dizia uma palavra. O cliente recebia os preços pelo job
# adiado e mais nada.
#
# O ACEITE é o que o publicador de fato decidiu, e ele é gravado na hora
# (`Tools::EntregaAceita`, uma lista na LINHA): aceita imediata ou adiada, grava; recusada, não
# grava nada. As IDENTIDADES que esta execução emitiu — `PRECOS_KEY`, `COMPARATIVO_KEY` — são a
# tabela de consulta de quem pergunta: a identidade diz o que procurar, a lista do aceite diz se foi
# assumido.
#
# AS DUAS METADES DO CRUZAMENTO NÃO TÊM A MESMA DURABILIDADE — e a rodada 5 afirmou que sim, o que
# é falso (medido na rodada 6, issue R19 / #418). A identidade do preço passou a ir ao banco na
# hora da EMISSÃO, pela mesma escrita de uma linha (`ToolRun#registrar_identidade_emitida!`) que
# grava a lista do aceite, e isso fecha UMA janela: a da morte do processo entre o aceite e o fim da
# passada, que deixava o cliente com o preço na tela e o fecho em silêncio. NÃO fecha a outra: esta
# lista viaja TAMBÉM no handle da ferramenta, e o `record_attempt!` do fim da passada a REGRAVA com
# a cópia em memória — duas passadas sobre a mesma linha (o retry do Sidekiq, o varredor cruzando
# com o motor) e o token da primeira some. A lista do ACEITE não sofre isso porque é uma MARCA do
# motor (`AsyncRunJob::MARCAS`), que o `record_attempt!` não toca.
#
# A saída candidata — ler esta lista pela LINHA, como o aceite já é lido — está na R19 com o custo
# declarado: hoje o handle é a rede de segurança da escrita imediata, e sem ele uma escrita que
# falhe perde a identidade de vez.
#
# (Por que a tabela de consulta é necessária: quem aceita é o publicador, e ele não distingue um
# preço de uma pergunta pelo dado que falta — as duas são "uma entrega". Quem distingue é a
# ferramenta, e ela só sabe o TEXTO na passada que o emite. Emitir sem ser aceito não prova nada;
# é por isso que a lista de emitidos nunca é lida sozinha.)
#
# OS ESCRITORES DESSAS CHAVES MORAM AQUI TAMBÉM, e não na classe: quem grava a identidade e quem a
# lê são o mesmo assunto, e separá-los é como as duas definições do token nasceram. São três, todos
# privados — `token_da_entrega`, `marcar_preco_legado` e `marcas_do_comparativo` —, chamados pela
# consulta (`build_progress`), pela passada que fecha (`Comparativo#fechar`) e pelo encerramento.
#
# DESDE A FATIA 3 DO #420 NÃO HÁ LOTE DE PREÇO. `PRECOS_KEY` e a prova legada só respondem pelas
# execuções abertas antes do deploy; para as novas, resultado entregue é o comparativo assumido.
#
# Separado da ferramenta pelo mesmo motivo de `Comparativo`, `Declaracao`, `Recusas`, `Envio` e
# `Veiculo`: é outro assunto, e a classe está no teto de linhas.
module Autonomia::Agents::Tools::Native::InsuranceQuote::Fecho
  extend ActiveSupport::Concern

  # A lista das identidades dos comparativos pedidos depois do fecho (#3478, `comparativo_tardio_assumido?`).
  COMPARATIVOS_TARDIOS_KEY = 'comparativos_tardios'.freeze

  # O COMPARATIVO NÃO PODE SER REFÉM DA SEGURADORA MAIS LENTA. Ele era gerado só no ramo `done`,
  # quando o portal marcava a cotação como `completed` — e em 08/09/2026 a execução entregou cinco
  # preços e estourou o prazo na 22ª consulta, então o PDF nunca saiu. O comparativo é o que o
  # cliente leva para decidir; os preços soltos no chat são o resumo dele.
  #
  # MAS ELE É TRABALHO NOVO NO PORTAL: `gerar_comparativo` faz login e uma chamada de até 65 s, e o
  # publicador ainda baixa o arquivo (até 20 s). No caminho do VARREDOR isso não sai — lá são até 500
  # linhas em sequência dentro de um cron, com 25 s de shutdown do Sidekiq, e quem é morto no meio joga
  # o resto do lote para a varredura seguinte, 10 min depois. O cliente fica com os
  # preços que já leu e com o fecho honesto sobre o que ele tem; o PDF do portal continua lá.
  #
  # E NÃO SE PEDE COMPARATIVO PARA QUEM NÃO TEM PREÇO. O comparativo é o complemento dos preços na
  # tela; sem nenhum deles ter sido aceito, gerá-lo é login mais uma chamada de até 65 s por uma
  # entrega que muito provavelmente será recusada pelo mesmo motivo que recusou a primeira — e o
  # cliente precisa, ali, da frase honesta de falha. A pergunta é a do ACEITE
  # (`resultado_entregue?`).
  #
  # O QUE DECIDE É `Comparativo#comparativo_por_tentar?`: alguma seguradora cotou, sobra tentativa e o
  # comparativo não foi assumido. Até a fatia 3 do #420 ele também exigia um lote de preço aceito; sem
  # lote, essa condição calaria o comparativo de toda execução que acaba pelo prazo.
  #
  # A IDENTIDADE VAI À LINHA ANTES DE O ENCERRAMENTO PUBLICAR, como em `Comparativo#fechar`: é por ela que
  # `resultado_entregue?`, logo depois, reconhece o comparativo aceito e o fecho não diz ao cliente que
  # ele pode pedir os valores ao lado do PDF que acabou de chegar.
  def closing_deliveries(handle, trabalho_novo: true)
    return [] unless trabalho_novo && comparativo_por_tentar?(handle.to_h)

    entrega = gerar_comparativo(handle.to_h, insistir: true)
    return [] if entrega.nil?

    gravar_na_linha { run.merge_handle!(marcas_do_comparativo(entrega)) } if run
    [entrega]
  end

  # O COMPARATIVO QUE AINDA VALE PEDIR DEPOIS DO FECHO (#3478): há preço emitido e nenhum comparativo foi assumido,
  # nem o do fecho (`comparativo_assumido?`) nem um tardio (`comparativo_tardio_assumido?`). Sem o teto de
  # `TETO_DE_TENTATIVAS`, que é das passadas da cotação: quem espaça e limita as tentativas tardias é o
  # `EntregaTardiaJob`.
  def reentrega_tardia?(handle)
    handle = handle.to_h
    Array(handle[self.class::DELIVERED_KEY]).any? && !comparativo_assumido?(handle) && !comparativo_tardio_assumido?(handle)
  end

  # O comparativo tardio já foi aceito ou já é mensagem (o retry do `EntregaTardiaJob` que caiu depois do aceite).
  def entrega_tardia_feita?(handle)
    comparativo_tardio_assumido?(handle.to_h)
  end

  # O comparativo tardio chegou ao CLIENTE (mensagem pública)? Com uma pessoa no comando ele vira nota interna para
  # ela (#313), e aí nem a fala da Lia nem a nota de "chegou" afirmam o arquivo. Decide pela mensagem, não por quem
  # está no comando agora: no retry, ou com a pessoa saindo logo depois, as duas coisas se separam.
  def entrega_tardia_publica?(handle)
    Array(handle.to_h[COMPARATIVOS_TARDIOS_KEY]).any? do |token|
      ::Autonomia::Agents::Tools::EntregaPublicada.para(run&.conversation, token)&.private == false
    end
  end

  # UM PEDIDO DO COMPARATIVO AO PORTAL, minutos depois do fecho (#3478). Em chat#585 o mesmo PDF que falhou no
  # prazo saiu minutos depois. A identidade vai à linha ANTES de publicar (`registrar_comparativo_tardio`).
  def entregas_tardias(handle)
    return [] unless reentrega_tardia?(handle)

    entrega = gerar_comparativo(handle.to_h)
    return [] if entrega.nil?

    registrar_comparativo_tardio(entrega)
    [entrega]
  end

  # RESULTADO DA COTAÇÃO É O QUE O PUBLICADOR ACEITOU: o comparativo e, nas execuções abertas antes da
  # fatia 3 do #420, o lote de preço. Nunca o `pedido` — a pergunta pelo dado
  # que falta também é uma entrega aceita (`poll` a devolve, e `delivered_count` a conta), e era por
  # ela que uma cotação que só perguntou dados fechava dizendo "o que chegou está aqui em cima" sem
  # nada em cima. E nunca a lista de `entregues`: ela avança na EMISSÃO, mesmo quando a publicação é
  # recusada.
  #
  # A PROVA LEGADA É UNIÃO, NÃO ALTERNATIVA (rodada 4): a linha que atravessou o deploy tem preço na
  # tela e nenhum token nosso, e uma emissão nova recusada não pode apagar esse preço da conta. Ela
  # também julga ACEITE, e não só emissão (rodada 5) — ver `prova_legada?`.
  #
  # (`self.class::` porque o nome curto não se resolve dentro de um módulo compacto — o mesmo
  # cuidado de `Comparativo`.)
  #
  # O COMPARATIVO ASSUMIDO TAMBÉM É RESULTADO (sonda E da rodada 2): com o lote de preços recusado pelo
  # publicador e o PDF aceito, o cliente tem o PDF e ficava sem frase nenhuma.
  def resultado_entregue?(handle)
    handle = handle.to_h

    Array(handle[self.class::PRECOS_KEY]).any? { |token| aceita?(token) } || comparativo_assumido?(handle) ||
      prova_legada?(handle)
  end

  # HÁ PREÇO GUARDADO E NENHUM RESULTADO CHEGOU AO CLIENTE (fatia 3 do #420): o comparativo falhou nas
  # tentativas, ou a execução acabou antes dele. O encerramento dispara então `valores_guardados`, e a Lia diz
  # que ele pode pedir os valores na conversa, em vez da falha ou do silêncio.
  def resultado_a_pedir?(handle)
    handle = handle.to_h
    Array(handle[self.class::DELIVERED_KEY]).any? && !resultado_entregue?(handle)
  end

  # SOBRA ENQUANTO O PORTAL NÃO TIVER FECHADO — e depois dele, enquanto faltar chegar o que já foi
  # emitido.
  #
  # "Sempre sobra, por construção" era falso, e o estado que o desmente é alcançável HOJE: o
  # `finish!('done')` vem DEPOIS do `record_attempt!` que persistiu o handle, então um worker morto
  # entre os dois deixa a linha `running` com o portal já fechado, e o varredor a encerra. Quem
  # recebeu os preços E o comparativo lia "algumas seguradoras não responderam a tempo".
  #
  # QUEM PROVA QUE O PORTAL FECHOU É `FECHADO_KEY`, e não `PDF_SENT_KEY`: a segunda só é gravada
  # quando houve comparativo assumido, e uma cotação que fecha sem comparativo não a grava —
  # ler a ausência como "ainda vem coisa" é a mesma frase falsa, pela outra ponta (Codex).
  #
  # A SEGUNDA METADE é o comparativo EMITIDO que não foi aceito: a publicação voltou `blocked` com a
  # identidade já gravada. Aí sobrou mesmo, e calar seria esconder do cliente que falta algo.
  #
  # A TERCEIRA (fatia 1 do PDF rápido, 13/09/2026) é o comparativo que ainda seria tentado
  # (`Comparativo#comparativo_por_tentar?`): a passada que fechou a cotação não conseguiu o PDF (a
  # geração falhou, ou o publicador não o aceitou) e a execução seguiu para pedir de novo. Se a
  # corrente de jobs morre antes da passada seguinte, quem encerra é o varredor, que não pede
  # comparativo (`trabalho_novo: false`); a resposta verdadeira ali é que sobrou o comparativo.
  # Esgotado o teto sem comparativo, não sobra.
  #
  # A QUARTA SAIU EM 21/09/2026. Ela lia `CONCLUSAO_KEY` (uma passada devolveu `done` e a linha não
  # fechou) como "sobrou o desfecho que o `done` ia publicar", e o varredor publicava o fecho no lugar
  # dele. Desde que quem termina com o comparativo na mão não recebe fecho (decisão do CEO), o desfecho
  # que o `done` publicaria ali é NADA, e a regra fazia o varredor contradizer o motor: o mesmo fecho
  # redundante, só que minutos depois, num deploy. O único leitor desta função é
  # `Encerramento#parcial`, que só pergunta com resultado entregue, então sem a quarta regra o
  # varredor chega ao mesmo silêncio que o `done`. O arquivo recusado continua coberto pela segunda e
  # pela terceira.
  #
  # As chaves lidas aqui sobrevivem ao corte das marcas do motor (`AsyncRunJob::MARCAS` não as lista),
  # então chegam pelo handle que o encerramento entrega.
  def resta_entregar?(handle)
    handle = handle.to_h
    !portal_fechado?(handle) || comparativo_pendente?(handle) || comparativo_por_tentar?(handle)
  end

  private

  # AS IDENTIDADES DOS COMPARATIVOS TARDIOS (#3478) ficam numa LISTA, escrita por `registrar_identidade_emitida!`, que
  # não é guardada pelo status: quando o `EntregaTardiaJob` roda, a linha já está `failed` ou `done`, e o
  # `merge_handle!` (que só escreve em linha `running`) não gravaria nada. Cada pedido ao portal devolve outra URL, e
  # com ela outra identidade; sem a lista, um segundo job pediria e publicaria um segundo PDF.
  def comparativo_tardio_assumido?(handle)
    Array(handle[COMPARATIVOS_TARDIOS_KEY]).any? do |token|
      aceita?(token) || ::Autonomia::Agents::Tools::EntregaPublicada.para(run&.conversation, token).present?
    end
  end

  def registrar_comparativo_tardio(entrega)
    token = token_da_entrega(entrega)
    gravar_na_linha { run.registrar_identidade_emitida!(COMPARATIVOS_TARDIOS_KEY, token) } if run && token.present?
  end

  # A ESCRITA IMEDIATA É REFORÇO, NUNCA REQUISITO: o valor segue no handle que a passada devolve, e
  # o `record_attempt!` do fim o persiste como sempre — esta escrita só fecha a janela entre os
  # dois. Falhar aqui degrada para o comportamento de antes, e nunca derruba a passada que acabou
  # de entregar preço ao cliente: o que levantasse subiria para o `advance` do motor, que trataria
  # uma entrega bem-sucedida como falha da consulta.
  def gravar_na_linha
    yield
  rescue StandardError => e
    Rails.logger.warn("[autonomia][insurance] identidade da entrega nao durou run=#{run&.id} #{e.class}")
  end

  # HAVIA PREÇO EMITIDO ANTES DE ESTA VERSÃO COMEÇAR A REGISTRAR O ACEITE? Gravado UMA vez, na
  # primeira consulta desta versão nesta execução (`build_progress`), e é o que dá COBERTURA à prova
  # legada: sem ele, a única maneira de saber se `entregues` guarda preço de antes seria a presença
  # da chave nova — e presença não é cobertura. Uma linha que atravessou o deploy com preço na tela
  # e emitiu um preço novo (recusado) passava a ser julgada só pelo token novo, e o preço antigo
  # sumia da conta: nem comparativo, nem uma palavra, para quem tinha preço na tela.
  #
  # `already` é `entregues` antes da consulta desta passada: o que a versão anterior publicou. Falso é o
  # caso comum — a execução que nasce depois do deploy —, e é ele que impede o fallback de reabrir a
  # frase falsa da rodada 1.
  def marcar_preco_legado(handle, already)
    return handle if handle.key?(self.class::PRECO_LEGADO_KEY)

    handle.merge(self.class::PRECO_LEGADO_KEY => Array(already).any?)
  end

  # A IDENTIDADE DO COMPARATIVO EMITIDO (`COMPARATIVO_KEY`), pela mesma definição do publicador: é por ela
  # que `Comparativo#comparativo_assumido?` pergunta à lista do aceite e à conversa se o publicador assumiu
  # o arquivo. Sem execução não há token, e aí não se grava nada. A ausência se resolve aqui, e não com um
  # `compact` sobre o handle mesclado, que apagaria qualquer outra chave nula do handle da ferramenta.
  #
  # NA EMISSÃO, SÓ A IDENTIDADE (rodada 2 da fatia 1 do PDF rápido, 13/09/2026). `PDF_SENT_KEY` é gravada
  # por `Comparativo#concluir_passada`, na passada que encontra o comparativo assumido: a emissão acontece
  # antes do download, e gravada aqui ela marcava como enviado o comparativo cujo download falhou.
  # `Comparativo#fechar` leva esta identidade à linha antes de publicar o arquivo (ver lá o porquê).
  def marcas_do_comparativo(pdf)
    token = token_da_entrega(pdf)
    token.blank? ? {} : { self.class::COMPARATIVO_KEY => token }
  end

  # O token de uma entrega DESTA execução, pela mesma definição que o publicador usa.
  def token_da_entrega(entrega)
    ::Autonomia::Agents::Tools::EntregaPublicada.token_de(run, entrega)
  end

  # A PROVA LEGADA DE QUE O PREÇO CHEGOU, e só para o preço emitido ANTES desta versão.
  #
  # A execução que já estava voando quando esta versão subiu emitiu o dela na versão anterior: o
  # handle tem `entregues` e nenhuma identidade nossa. Sem esta leitura, o fecho dessa linha conclui
  # "nenhum preço chegou" — e o cliente que já tinha preço na tela fica sem o comparativo E sem uma
  # palavra. É o incidente de 08/09/2026 de volta, durante toda a vida das execuções em voo.
  #
  # SÃO DUAS METADES, E ATÉ A RODADA 4 ELA EXIGIA SÓ UMA. `entregues` e `PRECO_LEGADO_KEY` são
  # EMISSÃO legada: as duas avançam na passada que emite, mesmo quando a publicação é recusada. Com
  # a emissão valendo sozinha, a linha em voo cujo preço da versão anterior foi RECUSADO publicava o
  # comparativo (mais uma chamada paga ao portal) e a frase "os preços acima são os que chegaram" —
  # sem nada acima —, onde a `main` dizia a frase honesta de falha. Era o defeito da rodada 1 de
  # volta, com a `main` acertando e esta PR errando. E pelo ramo da marca ele ficava permanente: a
  # emissão nova também recusada grava a cobertura como verdadeira, e o estado falso passava a valer
  # pelo resto da vida da linha.
  #
  # O ACEITE LEGADO É `delivered_count`, e ele existe (a auditoria da rodada 4 afirmou que "não há
  # outra prova possível", e isso era falso): a versão ANTERIOR já o incrementava só em publicação
  # ACEITA — imediata ou adiada — e nunca no aviso de espera nem nas frases de fecho, que não passam
  # por `deliver`. Nos dois estados defeituosos que motivaram a correção ele vale zero; na linha
  # legada de verdade vale um ou mais. E não há falso positivo pelo `pedido`: a pergunta pelo dado
  # que falta é contada, mas o handle dela nunca tem `entregues` (quem grava `entregues => []` é
  # `submeter`, e a recusa do `start` não chega lá), então a emissão legada já a exclui.
  #
  # O CONTADOR NÃO DIZ O QUE FOI ACEITO, e há um TERCEIRO estado em que ele mente a favor (rodada
  # 6): linha legada com os preços recusados, cujo COMPARATIVO desta versão foi aceito na mesma
  # passada — o contador vale um por causa dele, `entregues` é a emissão legada, e a prova legada
  # passa sem que preço nenhum tenha chegado. Para virar frase falsa ainda é preciso que a passada
  # morra antes do `record_attempt!` (com `portal_fechado` gravado não sobra nada e o fecho cala).
  # NÃO é regressão — a `main` publica a parcial por `delivered_count` sozinho, e pede o comparativo
  # pelo mesmo `entregues`. E NÃO SE FECHA AQUI, mas a justificativa da rodada 6 era forte demais: o
  # que não existe é o discriminador PERFEITO, não um discriminador honesto. Contar os aceites desta
  # versão de fato não serve (o contador sobe também na republicação deduplicada, que não acrescenta
  # token), mas existe algo melhor, achado na rodada 7: a FOTO DO CONTADOR no instante em que
  # `PRECO_LEGADO_KEY` é gravada. É a mesma escrita, e ela acontece dentro do `poll`, antes de
  # `AsyncRunJob#apply` aceitar qualquer coisa desta passada — então a foto é o aceite que a versão
  # ANTERIOR deixou, sem nada desta. Neste terceiro estado ela vale zero e separa o caso. REDUZ E NÃO
  # ELIMINA: a linha legada cujo COMPARATIVO da versão anterior foi aceito (com os preços recusados)
  # fotografa um, e continua passando. Trocar uma chave a mais no handle por uma redução parcial de
  # um estado que a `main` também tem é decisão de produto, e está na issue R19 (#418) com a
  # reprodução.
  #
  # O QUE TORNA ISTO SEGURO É A COBERTURA, não o valor lido: `PRECO_LEGADO_KEY` é gravada na
  # primeira emissão desta versão e responde, com o que se sabia NAQUELE momento, se havia preço de
  # antes. Toda execução nascida depois do deploy a grava como falsa na primeira emissão — inclusive
  # quando a publicação é recusada, porque ela é gravada na EMISSÃO —, então nenhuma alcança a prova
  # legada, e a frase falsa que a rodada 1 corrigiu não reabre. Um fallback por PRESENÇA da chave
  # nova (rodada 3) também não reabria, mas perdia o preço antigo da linha de histórico misto.
  #
  # Sem a marca, a linha nunca emitiu preço nesta versão e `entregues` é toda a emissão que existe.
  # Lista vazia não é preço: `submeter` grava `entregues => []` desde a primeira passada.
  def prova_legada?(handle)
    return false unless aceite_legado?
    return handle[self.class::PRECO_LEGADO_KEY].present? if handle.key?(self.class::PRECO_LEGADO_KEY)

    Array(handle[self.class::DELIVERED_KEY]).any?
  end

  # O publicador assumiu ALGUMA entrega desta execução? É a metade do ACEITE da prova legada, e o
  # contador é a única forma dela que a versão anterior deixou. Sem execução não há contador, e aí
  # não há prova nenhuma: o fecho cala, que é o lado conservador.
  def aceite_legado?
    run.present? && run.delivered_count.positive?
  end

  # O portal fechou? `FECHADO_KEY` é a resposta; `PDF_SENT_KEY` vale como prova para as execuções
  # que já estavam VOANDO quando esta versão subiu — ela só é gravada no mesmo ramo, depois
  # do `return … unless finished?(…)`, então quem a tem fechou. Sem esta segunda leitura, a
  # linha que atravessou o deploy com o comparativo entregue fecharia dizendo "algumas seguradoras
  # não responderam a tempo" a quem recebeu tudo — o defeito que esta entrega corrige, ressuscitado
  # pela janela do deploy.
  def portal_fechado?(handle)
    handle[self.class::FECHADO_KEY].present? || handle[self.class::PDF_SENT_KEY].present?
  end

  # O comparativo foi emitido e o publicador NÃO o assumiu? Sem token gravado não há emissão
  # conhecida — e o que não foi emitido não está faltando.
  def comparativo_pendente?(handle)
    token = handle[self.class::COMPARATIVO_KEY]
    token.present? && !aceita?(token)
  end

  def aceita?(token)
    ::Autonomia::Agents::Tools::EntregaAceita.aceita?(run, token)
  end
end
