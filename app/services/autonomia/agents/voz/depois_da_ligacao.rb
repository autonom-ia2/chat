# O turno de depois da ligação com a agente de voz (#3606 C1, C4 e E4): quando a ligação acaba, o agente de texto fala
# com o cliente por escrito, uma vez, com a ligação na memória (LinhaDoTempo).
#
# Ele fala quando há o que dizer:
# - C1: a agente encerrou com um combinado (Voz::Ferramentas::COMBINADO): o combinado vai por escrito, na hora;
# - C4: o cliente escreveu durante a ligação e ninguém respondeu ainda (o texto segurou, Voz::NaLigacao);
# - a ligação caiu (Ia::FimRuim, menos sem crédito): o agente chama o cliente para seguir por aqui.
# Sem nada disso, nada sai. A frase é do modelo (R19): esta classe só conta a ele o que aconteceu (nota_do_sistema).
#
# Quem pede: a Ponte no fim bom (Ia::Ligacao#depois) e o FimRuim no fim ruim. Quem garante que o pedido não se perde: o
# estado no registro (MARCA) e a varredura (Ia::SemPonte#depois_esquecido), que pede de novo o que ficou parado.
# Quem fala: Voz::DepoisDaLigacaoJob, pelo turno de evento (Operate::ResponderDepoisDaLigacao).
class Autonomia::Agents::Voz::DepoisDaLigacao
  MARCA = 'depois_da_ligacao'.freeze
  # A marca da fala no `content_attributes`: "ligacao:<id>". O retry e o pedido repetido acham a fala e não falam de novo.
  CHAVE = 'autonomia_depois_da_ligacao'.freeze
  TIPO = 'ligacao_terminou'.freeze
  PEDIDO = 'pedido'.freeze
  # O pedido que ficou parado mais que isto (o job não rodou ou morreu) é pedido de novo pela varredura.
  PARADO = 2.minutes
  Ferramentas = Autonomia::Agents::Voz::Ferramentas

  attr_reader :call

  # Grava o pedido no registro e enfileira o job. Nunca levanta: a falha vai ao log e a varredura pede de novo.
  def self.pedir(call)
    call.merge_meta!(MARCA => { 'estado' => PEDIDO, 'em' => Time.zone.now.to_i })
    Autonomia::Agents::Voz::DepoisDaLigacaoJob.perform_later(call.id)
  rescue StandardError => e
    Rails.logger.error("[voz] turno de depois não foi pedido call=#{call.id} #{e.class}")
  end

  def initialize(call)
    @call = call
  end

  def conversation
    @call.conversation
  end

  def agent
    @agent ||= Autonomia::Agents::Agent.find_by(id: meta[Waha::Ligacoes::Ia::Atendimento::MARCA], account_id: @call.account_id)
  end

  def tipo = TIPO

  def marca
    "ligacao:#{@call.id}"
  end

  def estado
    meta.dig(MARCA, 'estado')
  end

  # Já teve desfecho: o pedido repetido (a varredura, um job duplicado) não faz nada.
  def encerrado?
    estado.present? && estado != PEDIDO
  end

  # O estado final, com o porquê (falou, nada_a_dizer, inelegivel, fora_da_janela, falhou, sinal...).
  def marcar!(desfecho)
    @call.merge_meta!(MARCA => { 'estado' => desfecho.to_s, 'em' => Time.zone.now.to_i })
    Rails.logger.info("[voz] turno de depois call=#{@call.id} desfecho=#{desfecho}")
  end

  def combinado
    meta[Ferramentas::COMBINADO].to_s.squish.presence
  end

  def depende_da_equipe?
    combinado.present? && meta[Ferramentas::DA_EQUIPE] == true
  end

  # O motivo do fim ruim (Ia::FimRuim::MARCA), ou nil quando a ligação terminou bem.
  def caiu
    meta[Waha::Ligacoes::Ia::FimRuim::MARCA].presence
  end

  # Sem crédito, a mesma chave não escreve (o FimRuim já passou a conversa para a equipe).
  def caiu_e_escreve?
    caiu.present? && Waha::Ligacoes::Ia::FimRuim::ESCREVE.include?(caiu.to_sym)
  end

  # As mensagens do cliente desde que a ligação começou que ninguém respondeu: depois da última delas não há nenhuma
  # mensagem pública de saída (do agente, da Bia por escrito ou de uma pessoa).
  def pendentes
    @pendentes ||= begin
      desde = meta[Waha::Ligacoes::Ia::Ligacao::DESDE].to_i
      publicas = conversation.messages.where(private: false, message_type: %i[incoming outgoing]).where('messages.id > ?', desde)
      ultima_saida = publicas.where(message_type: :outgoing).maximum(:id).to_i
      desde.positive? ? publicas.where(message_type: :incoming).where('messages.id > ?', ultima_saida).reorder(:id).to_a : []
    end
  end

  def tem_o_que_dizer?
    return false if caiu.present? && !caiu_e_escreve?

    combinado.present? || pendentes.any? || caiu_e_escreve?
  end

  def mensagem(conversa = conversation)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .detect { |message| message.content_attributes.to_h[CHAVE].to_s == marca }
  end

  def publicado?(conversa = conversation)
    mensagem(conversa).present?
  end

  # O que o modelo recebe no lugar da mensagem do cliente. Texto para o MODELO, nunca para o cliente.
  def nota_do_sistema
    [
      'AVISO DO SISTEMA SOBRE A LIGAÇÃO DE VOZ DESTA CONVERSA. Isto não é mensagem da pessoa: é o sistema contando o que ' \
      'aconteceu, para você falar com ela agora, por escrito, na sua voz. O que foi dito na ligação está no contexto.',
      como_terminou,
      (do_combinado if combinado),
      (DAS_PENDENTES if pendentes.any?),
      FECHO
    ].compact.join("\n")
  end

  TERMINOU = 'A ligação com a pessoa terminou agora.'.freeze
  CAIU = 'A ligação com a pessoa caiu agora, por uma falha técnica do nosso lado, não por causa dela. Escreva para seguir ' \
         'a conversa por aqui, retomando o assunto da ligação, sem culpar a pessoa e sem detalhes técnicos.'.freeze
  DAS_PENDENTES = 'Durante a ligação a pessoa escreveu aqui: são as últimas mensagens dela no histórico. Responda o que ' \
                  'ainda não foi resolvido na ligação.'.freeze
  FECHO = 'O que você mandou por escrito durante a ligação já está no histórico: não repita. Nunca diga que a ligação foi ' \
          'gravada nem que você é uma IA. Se nada precisa ser dito agora, responda só com o sinal de silêncio.'.freeze

  private

  def meta
    @call.meta.to_h
  end

  def como_terminou
    caiu_e_escreve? ? CAIU : TERMINOU
  end

  def do_combinado
    "Ao encerrar a ligação, você registrou como combinado: #{JSON.generate(combinado)}. Mande isso por escrito, lembrando " \
      'que foi o combinado na ligação, de um jeito curto e claro.'
  end
end
