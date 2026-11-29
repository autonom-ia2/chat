# O PDF DA COTAÇÃO DE AUTO COMO CARTÃO "ANTES DA FALA" (#3273, T11). As ferramentas do Seguro Auto não postam nada: a
# `Gravacao` baixa o PDF da Justos logo depois do PUT anual e o guarda como blob (finalidade `FINALIDADE`); a ferramenta
# marca o cartão (`cartao`, `posicao: 'antes'`), e o `Operate::CartoesAntesDaFala` o posta sob o lock da conversa, logo
# antes da 1ª mensagem da resposta do turno (aceite: "o PDF, seguido das opções"). Turno que não responde não posta.
#
# A CHAVE DO CARTÃO É A COTAÇÃO E A GRAVAÇÃO (`"<id>:<gravacao>"`): se outro PUT gravou outro plano depois deste cartão
# (o `pdf` da cotação aponta outra gravação), o cartão não sai (`plano_mudou`): o cliente nunca recebe o PDF de um plano
# que não é o último gravado.
#
# O BLOB LEVA DADO PESSOAL (o nome achado pelo CPF, exceção aceita pelo produto, R-P18): vai só como anexo da mensagem do
# próprio cliente, sem legenda; o que não virou mensagem é apagado pelo varredor em 30 min (`blobs_sem_mensagem`,
# `ReapStaleRunsJob`). Com responsável na conversa vira nota privada, como o comparativo e o voucher da Bia.
class Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  Arquivo = Autonomia::Agents::Tools::EntregaDeArquivo
  TIPO_DO_CARTAO = 'cotacao_auto'.freeze
  CHAVE = 'autonomia_cotacao_auto'.freeze
  POSICAO = 'antes'.freeze
  FINALIDADE = 'cotacao_auto_do_turno'.freeze
  NOME_DO_ARQUIVO = 'cotacao-seguro-auto.pdf'.freeze
  SEPARADOR = ':'.freeze

  class << self
    # O cartão que a ferramenta marca no turno (`Delivery#trocar_cartao`), sem formato: a cotação e a gravação do PDF.
    def cartao(cotacao)
      { 'tipo' => TIPO_DO_CARTAO, 'chave' => "#{cotacao.id}#{SEPARADOR}#{cotacao.pdf.to_h['gravacao']}", 'rich_message' => nil,
        'posicao' => POSICAO }
    end

    def cartao?(cartao)
      cartao.to_h['tipo'] == TIPO_DO_CARTAO
    end

    # A cotação do cartão, só desta conversa; nil quando ela não existe mais.
    def cotacao_do(cartao, conversation)
      Autonomia::Agents::CotacaoDeAuto.find_by(id: partes(cartao).first.to_i, conversation_id: conversation.id)
    end

    # -> nil quando o cartão pode sair; senão o motivo do descarte.
    def motivo_para_nao_postar(cartao, conversation)
      cotacao = cotacao_do(cartao, conversation)
      return 'cotacao_sumiu' if cotacao.nil?
      return 'plano_mudou' if cotacao.pdf.to_h['gravacao'].to_s != partes(cartao).last.to_s

      'pdf_sumiu' unless ActiveStorage::Blob.exists?(id: cotacao.pdf.to_h['blob_id'])
    end

    # Os blobs do PDF da cotação sem mensagem, criados antes de `antes_de` (o turno foi descartado, ou o processo morreu
    # entre o blob e a mensagem). A finalidade é lida como JSON, no nível superior do `metadata`, como o voucher.
    def blobs_sem_mensagem(antes_de:, limite:)
      ActiveStorage::Blob.unattached.where(created_at: ...antes_de)
                         .where("#{Arquivo::METADATA_JSON_SQL} ->> :chave = :finalidade", chave: Arquivo::FINALIDADE_CHAVE,
                                                                                          finalidade: FINALIDADE)
                         .order(:created_at).limit(limite)
    end

    private

    def partes(cartao)
      cartao.to_h['chave'].to_s.split(SEPARADOR, 2)
    end
  end

  # `atributos`: o que o cartão grava na mensagem (o agente e o token do turno). Quem chama já tem o lock da conversa e
  # já conferiu que o cartão não saiu e que pode sair (`CartoesAntesDaFala`).
  def initialize(conversation:, cotacao:, sender_id:, atributos:)
    @conversation = conversation
    @cotacao = cotacao
    @sender_id = sender_id
    @atributos = atributos
  end

  # -> a mensagem com o PDF. Erro sobe para quem chama (`CartoesAntesDaFala`, que registra e deixa a resposta seguir).
  def postar!
    criar(ActiveStorage::Blob.find(@cotacao.pdf.to_h['blob_id']))
  end

  def criar(blob)
    Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(
        content: nil, attachments: [blob.signed_id], message_type: 'outgoing', sender_type: 'AgentBot',
        sender_id: @sender_id, private: @conversation.assignee_id.present?,
        content_attributes: @atributos.merge(CHAVE => @cotacao.id)
      )
    ).perform
  end
end
