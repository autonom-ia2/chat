# QUEM FICOU SEM PROPOSTA, E POR QUÊ, PARA A EQUIPE (chat#612 e #638, decisões do CEO de 23 e 24/09/2026).
#
# A Lia não fala com o cliente de quem ficou sem proposta: nem recusa, nem prazo, nem instabilidade. Diz só que a
# seguradora não trouxe proposta desta vez, e, quando nenhuma trouxe, que vai encaminhar para alguém da equipe
# (`Eventos`, `sem_aceitacao`). Quem assume precisa saber o motivo de cada uma, e ele está no resultado guardado: o
# texto que a seguradora escreveu ao recusar, a instabilidade que o conector apontou, ou a falta de resposta até o fim.
# No fecho da cotação isso vira NOTA INTERNA da conversa (`Tools::NotaInterna`): o cliente não a vê, e o modelo também
# não (o histórico da Lia e o do CRM leem só mensagens públicas).
module Autonomia::Agents::Tools::Native::InsuranceQuote::NotaDaEquipe
  extend ActiveSupport::Concern

  Guardado = ::Autonomia::Insurance::ResultadoPorSeguradora

  CABECALHO = 'Seguradoras sem proposta na cotação de %<cotacao>s (execução %<run>s). A IA não fala delas com o cliente. ' \
              'O motivo de cada uma:'.freeze
  RECUSOU = 'recusou e escreveu no portal: "%<texto>s"'.freeze
  INSTAVEL = 'estava instável no portal e não respondeu'.freeze
  SEM_RESPOSTA = 'não respondeu até o fim da cotação'.freeze
  CREDENCIAL = 'o portal recusou a credencial da corretora nesta seguradora'.freeze
  SEM_MOTIVO = 'não trouxe proposta, e o portal não disse por quê'.freeze
  # O DESFECHO QUE A EQUIPE PRECISA SABER (receita v3, R20, 25/09/2026). Nos três, a Lia fala com o cliente sem o
  # motivo, e até aqui a equipe não recebia nada: a falha ia só para o log. É fato do motor, por evento, e não a
  # leitura de texto nenhum. `falhou`: nenhum preço chegou ao cliente nem foi guardado; a causa varia (a abertura
  # falhou, o portal não respondeu, o prazo acabou, o worker morreu com a cotação aberta), e a frase não afirma
  # nenhuma: manda conferir o portal, onde a cotação pode ter preço. `incerta`: o envio ao portal saiu sem resposta, e a
  # cotação pode existir lá sem registro nosso (entrega 5). `valores_guardados`: há preço guardado e o comparativo em
  # PDF não chegou ao cliente.
  DESFECHOS = {
    'falhou' => 'A cotação de %<cotacao>s (execução %<run>s) terminou sem nenhum preço para o cliente. Confira no ' \
                'portal antes de cotar de novo: se ela chegou a abrir, os preços podem estar lá.',
    'incerta' => 'O envio da cotação de %<cotacao>s (execução %<run>s) ao portal ficou sem resposta: ela pode estar ' \
                 'aberta no portal sem registro aqui. Confira no portal antes de cotar de novo.',
    'valores_guardados' => 'O comparativo em PDF da cotação de %<cotacao>s (execução %<run>s) não chegou ao cliente. Os ' \
                           'preços estão guardados na cotação.'
  }.freeze
  # O PDF TARDIO PARA A EQUIPE (#3478), em palavras de quem atende. `agendada` substitui a nota do fecho quando a
  # plataforma vai tentar de novo: quem lê "não chegou" e manda à mão faz o cliente receber dois arquivos. `chegou` e
  # `nao_saiu` (ou `nao_saiu_sem_ia`, quando a IA não atende mais a conversa) fecham o assunto, um ou outro, sempre;
  # `chegou_com_atendente` é o `chegou` com uma pessoa no comando: o publicador grava o arquivo como NOTA INTERNA para
  # ela (#313, `AsyncPublisher#build_message!`), e é ela quem o encaminha ao cliente.
  ENTREGA_TARDIA = {
    agendada: 'O PDF com a comparação da cotação de %<cotacao>s não saiu no fim da cotação. A IA disse ao cliente que ' \
              'manda o arquivo em seguida, e só passa os preços por mensagem se ele pedir. A plataforma vai tentar mandar ' \
              'o PDF sozinha na próxima hora: não precisa fazer nada agora, e o resultado aparece aqui numa nova nota. ' \
              '(código interno %<run>s)',
    chegou: 'A plataforma conseguiu mandar agora ao cliente o PDF com a comparação da cotação de %<cotacao>s. Não ' \
            'precisa mandar. (código interno %<run>s)',
    chegou_com_atendente: 'O PDF com a comparação da cotação de %<cotacao>s ficou pronto e está nesta conversa, como nota ' \
                          'interna: o cliente ainda não recebeu, porque você está atendendo. Se ele ainda não tem o ' \
                          'arquivo, mande a ele com uma frase como: "Segue em arquivo a comparação das opções que te ' \
                          'passei." (código interno %<run>s)',
    nao_saiu: 'O PDF com a comparação da cotação de %<cotacao>s não foi mandado ao cliente. Se a IA ainda atende esta ' \
              'conversa, ela manda agora as opções e os preços por mensagem; confira na conversa. Se o cliente está sem ' \
              'as opções ou quer o arquivo, gere o PDF no portal e mande já, com uma frase como: "Segue em arquivo a ' \
              'comparação das opções da sua cotação." (código interno %<run>s)',
    # A conversa mudou de dono ou o agente deixou de atender: a IA não fala, e quem resolve é a pessoa.
    nao_saiu_sem_ia: 'O PDF com a comparação da cotação de %<cotacao>s não foi mandado ao cliente, e a IA não vai ' \
                     'mandar as opções por mensagem. Confira na conversa se o cliente já tem as opções; se não tem, ' \
                     'gere o PDF no portal e mande já, com uma frase como: "Segue em arquivo a comparação das ' \
                     'opções da sua cotação." (código interno %<run>s)'
  }.freeze

  # -> nenhuma seguradora trouxe preço, e ao menos uma recusou escrevendo o motivo? Então o desfecho é
  # `sem_aceitacao`: nada falhou, e a Lia não diz que a cotação não pôde ser feita.
  def sem_aceitacao?(handle)
    entradas = entradas_de(handle)
    entradas.none? { |entrada| entrada['desfecho'] == Guardado::COM_PRECO } &&
      entradas.any? { |entrada| recusa_escrita?(entrada) }
  end

  # -> o texto da nota interna, ou nil quando todas as seguradoras trouxeram preço (ou nada foi guardado). Lido no
  # fecho: quem ainda aguardava ali não respondeu até o fim.
  def nota_da_equipe(handle)
    sem_proposta = entradas_de(handle).reject { |entrada| entrada['desfecho'] == Guardado::COM_PRECO }
    return if sem_proposta.empty?

    cabecalho = format(CABECALHO, cotacao: cotacao_da_nota, run: run.id)
    [cabecalho, *sem_proposta.map { |entrada| "- #{entrada['nome']}: #{motivo_para_a_equipe(entrada)}" }].join("\n")
  end

  # -> a frase do desfecho para a equipe (`DESFECHOS`), ou nil para os outros desfechos.
  def nota_do_desfecho(tipo)
    modelo = DESFECHOS[tipo.to_s]
    modelo && format(modelo, cotacao: cotacao_da_nota, run: run.id)
  end

  # -> a nota do PDF tardio no estado dado (`ENTREGA_TARDIA`).
  def nota_da_entrega_tardia(estado)
    format(ENTREGA_TARDIA.fetch(estado), cotacao: cotacao_da_nota, run: run.id)
  end

  private

  def entradas_de(handle)
    handle.to_h[self.class::RESULTADO_KEY].to_h.values.map(&:to_h)
  end

  def recusa_escrita?(entrada)
    entrada['desfecho'] == Guardado::SEM_PROPOSTA && entrada[Guardado::TEXTO].present?
  end

  def motivo_para_a_equipe(entrada)
    return format(RECUSOU, texto: entrada[Guardado::TEXTO]) if recusa_escrita?(entrada)
    return SEM_RESPOSTA if entrada['desfecho'] == Guardado::AGUARDANDO
    return INSTAVEL if entrada['motivo'] == ::Autonomia::Insurance::MotivoDaRecusa::INSTABILIDADE
    return CREDENCIAL if entrada[Guardado::CONTA_DA_CORRETORA]

    SEM_MOTIVO
  end

  # O ramo e o bem, como a equipe os lê ("auto, Nivus").
  def cotacao_da_nota
    item = run.arguments.to_h.stringify_keys['item'].to_s.squish.presence
    [::Autonomia::Insurance::Faixa.ramo(run.faixa).presence || 'auto', item].compact.join(', ')
  end
end
