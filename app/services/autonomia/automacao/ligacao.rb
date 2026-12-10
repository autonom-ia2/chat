# Os gatilhos da ligação (#3637, item 2): "Ligação recebida", "Ligação perdida" e "Ligação encerrada com resumo". Quem
# chama é o AutomacaoListener, com os eventos de domínio da ligação (Call::Eventos, no overlay), que já saem uma vez
# por ligação e por tipo. Rodam na conversa da ligação.
#
# A marca do evento é o tipo com a ligação ("ligacao.perdida:<id>"): o evento repetido não abre outra execução, e cada
# ligação abre a sua. As três são de conversa e valem com o motor, como "mensagem que falhou"; o editor só as oferece
# com as ligações pelo painel ligadas na conta (`requer` no catálogo, CatalogoDoEsquema), porque sem elas nenhuma
# ligação chega ao painel e o gatilho nunca dispara.
module Autonomia::Automacao::Ligacao
  # O tipo do gatilho é o nome do evento.
  RECEBIDA = Events::Types::LIGACAO_RECEBIDA
  PERDIDA = Events::Types::LIGACAO_PERDIDA
  COM_RESUMO = Events::Types::LIGACAO_ENCERRADA_COM_RESUMO
  TIPOS = [RECEBIDA, PERDIDA, COM_RESUMO].freeze
  # O "não entraria" do ensaio na conversa sem a ligação do gatilho, um texto por gatilho.
  FORA_DO_ENSAIO = { RECEBIDA => 'sem_ligacao_recebida', PERDIDA => 'sem_ligacao_perdida', COM_RESUMO => 'sem_ligacao_com_resumo' }.freeze
  # A flag das ligações pelo painel (Waha::Ligacoes::Chave::FLAG, no overlay).
  FLAG = 'ligacoes_no_painel'.freeze
  GRUPO = 'ligacao'.freeze

  module_function

  def da_ligacao?(tipo) = TIPOS.include?(tipo.to_s)

  # O resumo das ligações na conta, para o editor (AutomacoesController#passos): 'ativo' ou 'sem_chave' (sem a chave da
  # OpenAI, o gatilho do resumo nunca dispara). nil sem as ligações (fora do overlay).
  def resumo_na_conta(account)
    return unless defined?(::Waha::Ligacoes::Resumo)

    ::Waha::Ligacoes::Resumo.chave_ativa(account) ? 'ativo' : 'sem_chave'
  end

  # O ensaio (ConversasDoEnsaio): a conversa tem uma ligação que daria este gatilho? Sem nenhuma, "não entraria".
  def na_conversa?(conversa, tipo)
    return false unless defined?(::Call)

    ligacoes = ::Call.where(conversation_id: conversa.id).to_a
    case tipo
    when RECEBIDA then ligacoes.any?(&:incoming?)
    when PERDIDA then ligacoes.any?(&:perdida?)
    else ligacoes.any? { |call| call.meta.to_h.dig('resumo', 'estado') == 'pronto' }
    end
  end

  def comecar(call, tipo)
    return if call.nil?

    ::Autonomia::Automacao::Escuta.comecar(call.conversation, tipo, evento: "#{tipo}:#{call.id}")
  end
end
