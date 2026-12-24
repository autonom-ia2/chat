# A EQUIPE RESOLVE (#4148): o agente não conseguiu falar do seguro do cliente e a conversa foi para a equipe. Quem a recebe lê, no alto
# da conversa, o motivo em uma frase, toca no botão que resolve, e o agente volta sozinho com a resposta que ficou parada.
#
# Cada peça:
# - `Motivo`: a consulta do agente (Native::SegurosDoCliente) diz por que não deu, e fica registrado;
# - `Estado`: o que a faixa mostra agora, ou nada;
# - `Clientes`: a busca de "Quem é este cliente?";
# - `Resolver`: o toque de quem resolve, e o "Desfazer";
# - `PdfResolvido`: o PDF que faltava foi guardado ou conferido, por qualquer tela;
# - `PdfDaConversa`: o PDF que o cliente mandou, para o seguro que está sem ele;
# - `SeguroLido`: o PDF do seguro que faltava, lido (Carteira::DeFora::Ler) e guardado na ficha do cliente;
# - `Andar` (Carteira::ComAEquipeJob): espera a leitura, aplica o que foi resolvido e devolve a conversa ao agente.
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
  FALTA_DADO = 'FALTA_DADO'.freeze

  # Os passos. Abertos: a faixa espera um toque (PEDINDO, FALHOU) ou diz o que está acontecendo (LENDO, PRONTO, APLICANDO).
  PEDINDO = 'pedindo'.freeze
  LENDO = 'lendo'.freeze
  PRONTO = 'pronto'.freeze
  APLICANDO = 'aplicando'.freeze
  FALHOU = 'falhou'.freeze
  RESPONDIDO = 'respondido'.freeze
  # O agente conseguiu sozinho, numa consulta seguinte.
  PASSOU = 'passou'.freeze
  EM_ANDAMENTO = [LENDO, PRONTO, APLICANDO].freeze

  PARA_DESFAZER = 10.seconds
  # O que está em andamento há mais tempo que isto parou no meio: a faixa oferece tentar de novo.
  TETO = 20.minutes

  # Quem decide é quem está vendo a conversa.
  SO_NA_TELA_DO_GUIA = {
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

  # O seguro como a faixa e a lista de clientes o escrevem.
  def do_seguro(apolice)
    { tipo: apolice.tipo, ramoOriginal: apolice.ramo_original, seguradora: apolice.seguradora, bem: apolice.bem }
  end

  # Alguém da equipe já escreveu ao cliente depois da pergunta dele.
  def pessoa_respondeu?(conversa, registro)
    conversa.messages.chat.outgoing.where(sender_type: 'User').where('messages.id > ?', registro.message_id.to_i)
            .any? { |mensagem| Autonomia::Agents::Operate::PessoaDaEquipe.da_pessoa?(mensagem) && !mensagem.failed? }
  end
end
