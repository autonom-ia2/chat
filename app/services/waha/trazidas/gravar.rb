# Grava uma mensagem do histórico entregue pelo conector (#3326). Com a linha da importação travada: a mesma mensagem duas
# vezes, em duas conexões ao mesmo tempo, entra uma vez só, e os números batem com o que foi gravado. A que já está no painel
# sem o id do WhatsApp também não entra de novo (Waha::Trazidas::JaNoPainel).
#
# Entra na última conversa do contato nesta caixa, e só cria conversa para quem não tem nenhuma. A conversa não muda aqui:
# quem arruma situação, visto e datas é o Waha::Trazidas::Arrumar, no fim.
class Waha::Trazidas::Gravar
  CRIADA = 'criada'.freeze
  JA_EXISTIA = 'ja_existia'.freeze
  RECUSADA = 'recusada'.freeze
  Resultado = Struct.new(:nome, :motivo, :mensagem, keyword_init: true)

  # A importação já acabou, ou não é mais a vez dela.
  class Encerrada < StandardError; end

  # Estes faltaram de verdade, e a pessoa precisa saber. Grupo não pedido, canal e fora do período não são falta.
  FALTARAM = %w[vazia invalida].freeze

  def initialize(trazida, pacote)
    @trazida = trazida
    @pacote = pacote
  end

  def perform
    sem_avisar_do_contato do
      @trazida.with_lock do
        raise Encerrada unless @trazida.recebendo?

        resultado.tap { |gravado| contar!(gravado) }
      end
    end
  end

  private

  def resultado
    motivo = motivo_da_recusa
    return Resultado.new(nome: RECUSADA, motivo: motivo) if motivo

    Waha::UmaVezSo.travar!(@trazida.inbox_id, @pacote.id_curto)
    existente = pelo_id
    return ja_existia(existente) if existente

    criar_ou_achar
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[waha][trazida] mensagem inválida trazida=#{@trazida.id} campos=#{e.record.errors.attribute_names.join(',')}")
    Resultado.new(nome: RECUSADA, motivo: 'invalida')
  end

  # O id curto sozinho não diz de quem é: a mensagem de lista de transmissão chega a cada pessoa com o mesmo.
  def pelo_id
    Message.unscoped.where(inbox_id: @trazida.inbox_id, source_id: @pacote.ids_possiveis).includes(:conversation).find do |mensagem|
      mensagem.source_id != @pacote.id_curto || mensagem.conversation.contact_id == contact_inbox.contact_id
    end
  end

  # Só depois de montada e gravada a mensagem tem a forma da que chega ao vivo. Se ela já estava no painel, a gravação é desfeita
  # aqui mesmo, antes de qualquer efeito, e a que já estava ganha o id: responde por esta, e por mais nenhuma.
  def criar_ou_achar
    achada = nil
    criada = Message.transaction(requires_new: true) do
      nova = criar!
      achada = Waha::Trazidas::JaNoPainel.new(nova, @pacote).mensagem
      raise ActiveRecord::Rollback if achada

      nova
    end
    return Resultado.new(nome: CRIADA, mensagem: criada) if achada.nil?

    achada.update_columns(source_id: @pacote.id_curto) if achada.source_id.nil? # rubocop:disable Rails/SkipsModelValidations -- sem evento nem aviso
    ja_existia(achada)
  end

  def ja_existia(existente)
    Waha::UmaVezSo.completar(existente, @pacote.arquivos) if existente.importada?
    Resultado.new(nome: JA_EXISTIA, mensagem: existente)
  end

  def motivo_da_recusa
    return 'sem_identificacao' unless @pacote.identificada?
    return 'canal' if @pacote.canal?
    return 'grupo' if @pacote.grupo? && !@trazida.com_grupos
    return 'fora_do_periodo' unless @trazida.no_periodo?(@pacote.data)

    'vazia' if @pacote.vazia?
  end

  def criar!
    Waha::Trazidas::NovaMensagem.new(@trazida, @pacote, conversa).criar!
  end

  def contact_inbox
    @contact_inbox ||= Waha::Trazidas::Contato.new(@trazida, @pacote).contact_inbox
  end

  def conversa
    Conversation.where(account_id: @trazida.account_id, inbox_id: @trazida.inbox_id, contact_id: contact_inbox.contact_id)
                .reorder(id: :desc).first || nova_conversa(contact_inbox)
  end

  # Nasce resolvida: se o cliente ficou sem resposta, o Arrumar a abre.
  def nova_conversa(contact_inbox)
    Conversation.create!(account_id: @trazida.account_id, inbox_id: @trazida.inbox_id, contact_id: contact_inbox.contact_id,
                         contact_inbox_id: contact_inbox.id, status: :resolved, created_at: @pacote.data,
                         last_activity_at: @pacote.data,
                         additional_attributes: { 'history_import' => true, Waha::Trazida::CHAVE => @trazida.id })
  end

  def contar!(resultado)
    novos = { ultimo_sinal_em: Time.current, **ponto }
    case resultado.nome
    when CRIADA
      novos[:trazidas] = @trazida.trazidas + 1
      novos[:sem_arquivo] = @trazida.sem_arquivo + 1 if @pacote.arquivo_que_faltou
    when JA_EXISTIA then novos[:ja_existiam] = @trazida.ja_existiam + 1
    else novos[:falharam] = @trazida.falharam + 1 if FALTARAM.include?(resultado.motivo)
    end
    @trazida.update!(novos)
  end

  # Até onde chegou só anda para a frente.
  def ponto
    return {} unless @trazida.no_periodo?(@pacote.data) && (@trazida.chegou_em.nil? || @pacote.data >= @trazida.chegou_em)

    { chegou_em: @pacote.data, chegou_id: @pacote.id }
  end

  # O evento do contato sai depois da gravação, então a marca cobre a transação inteira.
  def sem_avisar_do_contato
    antes = Current.suppress_contact_events
    Current.suppress_contact_events = true
    yield
  ensure
    Current.suppress_contact_events = antes
  end
end
