# A EQUIPE RESOLVE (#4148): o agente não conseguiu falar do seguro do cliente e a conversa foi para a equipe. Quem a recebe lê, no alto
# da conversa, o motivo em uma frase, toca no botão que resolve, e o agente volta sozinho com a resposta que ficou parada.
#
# Cada peça:
# - `Motivo`: a consulta do agente (Native::SegurosDoCliente) diz por que não deu, e fica registrado;
# - `Estado`: o que a faixa mostra agora, ou nada;
# - `Pergunta`: o que o cliente perguntou, para quem vai responder no lugar do agente;
# - `Clientes`: a busca de "Quem é este cliente?";
# - `Resolver`: o toque de quem resolve, e o "Desfazer";
# - `PdfResolvido`: o PDF que faltava foi guardado ou conferido, por qualquer tela;
# - `PdfDaConversa`: o PDF que o cliente mandou, para o seguro que está sem ele;
# - `SeguroLido`: o PDF do seguro que faltava, lido (Carteira::DeFora::Ler) e guardado na ficha do cliente;
# - `Andar` (Carteira::ComAEquipeJob): espera a leitura, aplica o que foi resolvido e devolve a conversa ao agente;
# - Carteira::ComAEquipeListener: o cliente que voltou a escrever depois das 24 horas, e a fala do agente que o canal não entregou.
#
# O REGISTRO é um AgentEvent (`seguro_com_a_equipe`) por passo, só de acréscimo: o último da conversa é o estado. `message_id` é a
# pergunta do cliente. O `metadata` leva só rótulos e ids; o CPF nunca (`Documento`).
#
# O TOQUE SÓ VALE DEPOIS DE `PARA_DESFAZER`: até lá nada foi mudado, e o "Desfazer" é só voltar ao passo de antes.
module Carteira::ComAEquipe
  # Os motivos, como a tela os conhece.
  QUEM = 'QUEM'.freeze
  CONFERIR = 'CONFERIR'.freeze
  SEM_SEGURO = 'SEM_SEGURO'.freeze
  SEM_PDF = 'SEM_PDF'.freeze
  PDF_DIFERENTE = 'PDF_DIFERENTE'.freeze
  # A leitura não garante que o PDF é só deste seguro: quem olha é a pessoa.
  PDF_NAO_CONFIRMADO = 'PDF_NAO_CONFIRMADO'.freeze
  # O PDF que está no seguro traz o de outra pessoa: só outro PDF resolve.
  PDF_DE_OUTRO = 'PDF_DE_OUTRO'.freeze
  FALTA_DADO = 'FALTA_DADO'.freeze
  DO_PDF = [SEM_PDF, PDF_DIFERENTE, PDF_NAO_CONFIRMADO, PDF_DE_OUTRO].freeze
  # Carteira::Coberturas.motivo_do_pdf => o motivo da tela.
  DO_QUE_FOI_LIDO = {
    Carteira::Coberturas::SEM_PDF => SEM_PDF, Carteira::Coberturas::PDF_DIFERENTE => PDF_DIFERENTE,
    Carteira::Coberturas::PDF_NAO_CONFIRMADO => PDF_NAO_CONFIRMADO, Carteira::Coberturas::PDF_DE_OUTRA_PESSOA => PDF_DE_OUTRO
  }.freeze
  # Impedem de mandar o arquivo, e não de responder por ele.
  SO_PARA_MANDAR = [PDF_NAO_CONFIRMADO, PDF_DE_OUTRO].freeze

  # Os passos. Abertos: a faixa espera um toque (PEDINDO, FALHOU) ou diz o que está acontecendo (LENDO, PRONTO, APLICANDO).
  PEDINDO = 'pedindo'.freeze
  LENDO = 'lendo'.freeze
  PRONTO = 'pronto'.freeze
  APLICANDO = 'aplicando'.freeze
  FALHOU = 'falhou'.freeze
  RESPONDIDO = 'respondido'.freeze
  # O agente disse ao cliente o que achou, e a equipe completa.
  FALTA = 'falta'.freeze
  # Resolvido depois das 24 horas do WhatsApp: o agente responde quando o cliente escrever de novo.
  ESPERANDO = 'esperando'.freeze
  # O agente conseguiu sozinho, numa consulta seguinte.
  PASSOU = 'passou'.freeze
  EM_ANDAMENTO = [LENDO, PRONTO, APLICANDO].freeze

  PARA_DESFAZER = 10.seconds
  # O que está em andamento há mais tempo que isto parou no meio: a faixa oferece tentar de novo.
  TETO = 20.minutes

  # Um app conectado não decide por quem está vendo a conversa.
  SO_NA_TELA_DOS_APPS = {
    'GET conversations/:conversation_id/seguro_com_a_equipe' => 'seguro_com_a_equipe',
    'POST conversations/:conversation_id/seguro_com_a_equipe' => 'seguro_com_a_equipe',
    'POST conversations/:conversation_id/seguro_com_a_equipe/clientes' => 'seguro_com_a_equipe',
    'GET conversations/:conversation_id/seguro_com_a_equipe/arquivos' => 'seguro_com_a_equipe'
  }.freeze

  module_function

  def registros(conversa)
    Autonomia::Agents::AgentEvent.seguro_com_a_equipe.where(account_id: conversa.account_id, conversation_id: conversa.id)
  end

  def ultimo(conversa) = registros(conversa).order(:id).last

  # O passo seguinte a `registro`, com os dados dele e os novos (nil tira). `origem` é o primeiro passo desta resolução.
  def seguir(registro, passo, **dados)
    de_antes = registro.metadata.to_h
    Autonomia::Agents::AgentEvent.create!(
      agent: registro.agent, account_id: registro.account_id, conversation_id: registro.conversation_id, message_id: registro.message_id,
      event_type: :seguro_com_a_equipe,
      metadata: { 'origem' => registro.id }.merge(de_antes, dados.stringify_keys, 'passo' => passo).compact
    )
  end

  # O que falta no PDF deste seguro para responder destes assuntos (Carteira::Coberturas::ASSUNTOS), quando um toque da equipe resolve.
  # -> o motivo, ou nil. O PDF que ainda não foi lido, e o que não diz a resposta, não têm botão que resolva.
  def motivo_do_pdf(apolice, assuntos)
    return if assuntos.all? { |assunto| Carteira::Coberturas.serve?(apolice, assunto) }

    motivo = DO_QUE_FOI_LIDO[Carteira::Coberturas.motivo_do_pdf(apolice)]
    return if motivo.nil? || !falta_no_pdf?(motivo, apolice)

    motivo unless so_para_mandar?(motivo, apolice) && assuntos.exclude?(Carteira::Coberturas::PDF)
  end

  # O PDF diferente do cadastro, mas do mesmo carro da mesma pessoa, já responde (#4184).
  def so_para_mandar?(motivo, apolice)
    SO_PARA_MANDAR.include?(motivo) || (motivo == PDF_DIFERENTE && !Carteira::Coberturas.parado?(apolice.coberturas))
  end

  # Um dos DO_PDF ainda é verdade.
  def falta_no_pdf?(motivo, apolice)
    return false if apolice.nil?
    return !apolice.pdf.attached? if motivo == SEM_PDF
    return Carteira::Pdf::Conferencia.aviso(apolice).present? if motivo == PDF_DIFERENTE

    agora = Carteira::Coberturas.motivo_do_pdf(apolice)
    # O "Não é" vale para o PDF que a leitura não garantiu.
    agora == Carteira::Coberturas::PDF_NAO_CONFIRMADO || (motivo == PDF_DE_OUTRO && agora == Carteira::Coberturas::PDF_DE_OUTRA_PESSOA)
  end

  # O PDF ainda está sendo lido, e a resposta de algum destes assuntos depende disso.
  def lendo?(apolice, assuntos)
    assuntos.any? { |assunto| !Carteira::Coberturas.pronta?(apolice, assunto) } && Carteira::Coberturas.lendo?(apolice)
  end

  # O seguro como a faixa e a lista de clientes o escrevem.
  def do_seguro(apolice)
    { tipo: apolice.tipo, ramoOriginal: apolice.ramo_original, seguradora: apolice.seguradora, bem: apolice.bem }
  end

  # Alguém da equipe já respondeu o cliente depois da pergunta dele. O modelo de mensagem só o chama de volta.
  def pessoa_respondeu?(conversa, registro) = da_equipe(conversa, registro).any? { |mensagem| !modelo?(mensagem) }

  # O último modelo de mensagem que alguém da equipe mandou depois da pergunta, ou nil.
  def modelo_enviado(conversa, registro) = da_equipe(conversa, registro).select { |mensagem| modelo?(mensagem) }.max_by(&:id)

  # O modelo que o cliente já respondeu não o chama outra vez.
  def chamado?(conversa, registro) = modelo_enviado(conversa, registro)&.id.to_i > conversa.messages.incoming.maximum(:id).to_i

  # Quem perguntou não é mais quem lê esta conversa: a ficha passou para outro WhatsApp, ou já não dá para saber de quem ela é (#4147). O
  # agente não fala, e a conversa segue com a equipe.
  def outro_numero?(conversa, registro)
    !Carteira::NumeroDaConversa.conhecido?(conversa) || Carteira::NumeroDaConversa.trocou_depois_de?(conversa, Evento.new(registro).pedida_em)
  end

  # Passadas as 24 horas, o canal não entrega a fala do agente.
  def fora_do_prazo?(conversa) = !conversa.can_reply_automatically?

  # O que alguém da equipe escreveu ao cliente depois da pergunta, e saiu.
  def da_equipe(conversa, registro)
    conversa.messages.chat.outgoing.where(sender_type: 'User').where('messages.id > ?', registro.message_id.to_i)
            .select { |mensagem| Autonomia::Agents::Operate::PessoaDaEquipe.da_pessoa?(mensagem) && !mensagem.failed? }
  end

  def modelo?(mensagem) = mensagem.additional_attributes.to_h['template_params'].present?
end
