# A MINUTA COMO CARTÃO "ANTES DA FALA" (#3967), no molde do PDF da cotação de auto (`SeguroAuto::EntregaDaCotacao`): a ferramenta
# guarda o PDF e marca o cartão, e o turno o posta antes da resposta. É o rascunho da apólice que o cliente confere, e a emissão
# só segue quando ele chegou (`saiu?`).
#
# O PDF pode ter nome e documento de uma pessoa: vai só na conversa de quem pediu, sem legenda, e o que não virou mensagem é
# apagado pelo varredor (`ReapStaleRunsJob`). Com responsável na conversa vira nota privada.
class Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta
  Arquivo = Autonomia::Agents::Tools::EntregaDeArquivo
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  Saida = Autonomia::Agents::Operate::SaidaDaMensagem
  TIPO_DO_CARTAO = 'minuta_garantia'.freeze
  CHAVE = 'autonomia_minuta_garantia'.freeze
  FINALIDADE = 'minuta_garantia_do_turno'.freeze
  NOME_DO_ARQUIVO = 'minuta-seguro-garantia.pdf'.freeze
  FALHAS_DO_PDF = [Autonomia::Seguradoras::Akad::Erro, ActiveStorage::Error].freeze

  class << self
    def cartao(cotacao)
      { 'tipo' => TIPO_DO_CARTAO, 'chave' => cotacao.id.to_s, 'rich_message' => nil, 'posicao' => 'antes' }
    end

    def cartao?(cartao)
      cartao.to_h['tipo'] == TIPO_DO_CARTAO
    end

    def cotacao_do(cartao, conversation)
      Cotacao.find_by(id: cartao.to_h['chave'], conversation_id: conversation.id)
    end

    # -> nil quando o cartão pode sair; senão o motivo do descarte. Só a cotação mais nova de cada garantia: a anterior tem o dado
    # que o cliente corrigiu.
    def motivo_para_nao_postar(cartao, conversation)
      cotacao = cotacao_do(cartao, conversation)
      return 'cotacao_sumiu' if cotacao.nil?
      return 'cotacao_trocada' unless Cotacao.vigentes_da_conversa(conversation.id, cotacao.autonomia_agent_id).include?(cotacao)
      # Vencida ou aposentada depois de marcada: o cliente conferiria um rascunho que não emite mais.
      return 'cotacao_vencida' if cotacao.vencida?

      'pdf_sumiu' unless ActiveStorage::Blob.exists?(id: cotacao.cotacao['minuta'])
    end

    # A mensagem com a minuta desta cotação, de preferência a que o canal já aceitou. Nem a nota privada nem a que falhou contam.
    def mensagem(cotacao)
      minutas = cotacao.conversation.messages.outgoing.where(sender_type: 'AgentBot', private: false).where.not(status: :failed)
                       .where('content_attributes::text LIKE ?', "%#{CHAVE}%")
                       .select { |message| message.content_attributes.to_h[CHAVE].to_s == cotacao.id.to_s }
      minutas.find { |message| Saida.saiu?(message) } || minutas.first
    end

    # O canal aceitou a minuta? Na conversa e ainda na fila não conta: o envio pode falhar.
    def saiu?(cotacao)
      message = mensagem(cotacao)
      message.present? && Saida.saiu?(message)
    end

    # A minuta guardada, ou baixada agora: a que falhou antes é pedida de novo. -> tem minuta?
    def garantir(cliente, cotacao)
      ActiveStorage::Blob.exists?(id: cotacao.cotacao['minuta']) || guardar(cliente, cotacao)
    end

    # Baixa a minuta e a guarda na cotação. -> guardou? O PDF que falhou não para a venda: só ids, a classe e o código no log.
    def guardar(cliente, cotacao)
      blob = gravar(cliente.minuta(cotacao.cotacao['id']), NOME_DO_ARQUIVO)
      # Relida sob o lock: o download leva segundos, e a recusa do canal gravada no marco dos supostos (#3989) não se perde.
      cotacao.with_lock { cotacao.update!(cotacao: cotacao.cotacao.merge('minuta' => blob.id)) }
    rescue *FALHAS_DO_PDF => e
      Rails.logger.warn("[autonomia][seguro_garantia] minuta_nao_saiu conv=#{cotacao.conversation_id} cotacao=#{cotacao.id} #{e.class.name}")
      false
    end

    # -> o blob do PDF, já no armazenamento e sem mensagem. O que falhou na subida vai para a limpeza, e o erro sobe.
    def gravar(bytes, nome)
      io = StringIO.new(bytes)
      blob = ActiveStorage::Blob.build_after_unfurling(io: io, filename: nome, content_type: 'application/pdf', identify: false,
                                                       metadata: Arquivo.marca(run_id: nil, finalidade: FINALIDADE))
      blob.save!
      blob.upload_without_unfurling(io)
      blob
    rescue ActiveStorage::Error
      Arquivo.agendar_limpeza(blob, contexto: 'garantia') if blob.persisted?
      raise
    end

    def blobs_sem_mensagem(antes_de:, limite:)
      ActiveStorage::Blob.unattached.where(created_at: ...antes_de)
                         .where("#{Arquivo::METADATA_JSON_SQL} ->> :chave = :finalidade", chave: Arquivo::FINALIDADE_CHAVE,
                                                                                          finalidade: FINALIDADE)
                         .order(:created_at).limit(limite)
    end
  end

  def initialize(conversation:, cotacao:, sender_id:, atributos:)
    @conversation = conversation
    @cotacao = cotacao
    @sender_id = sender_id
    @atributos = atributos
  end

  # -> a mensagem. Erro sobe para quem chama (`CartoesAntesDaFala`, `CartoesNaLigacao`).
  def postar!
    blob = ActiveStorage::Blob.find(@cotacao.cotacao['minuta'])
    Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(
        content: nil, attachments: [blob.signed_id], message_type: 'outgoing', sender_type: 'AgentBot', sender_id: @sender_id,
        private: @conversation.assignee_id.present?, content_attributes: @atributos.merge(CHAVE => @cotacao.id)
      )
    ).perform
  end
end
