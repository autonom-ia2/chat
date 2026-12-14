# O PDF DA COTAÇÃO DE AUTO COMO CARTÃO "ANTES DA FALA" (#3273, T11). As ferramentas do Seguro Auto não postam nada: a
# `Gravacao` baixa o PDF da Justos logo depois do PUT anual e o guarda como blob (finalidade `FINALIDADE`); a ferramenta
# marca o cartão (`cartao`, `posicao: 'antes'`), e o `Operate::CartoesAntesDaFala` o posta sob o lock da conversa, antes
# da 1ª mensagem da resposta do turno, que só sai depois que o PDF saiu para o canal (aceite: "o PDF, seguido das
# opções"; a ordem está no `CartoesAntesDaFala`). Turno que não responde não posta.
#
# A CHAVE DO CARTÃO É A COTAÇÃO E A GRAVAÇÃO (`"<id>:<gravacao>"`). O cartão só sai quando as três gravações batem: a
# da cotação (`gravado`, o último PUT), a do PDF guardado (`pdf`) e a do cartão (T11 correção 1). Se outro PUT gravou
# outro plano depois deste cartão, com ou sem PDF novo (a `Gravacao` esvazia o `pdf` quando grava sem PDF), o cartão não
# sai (`plano_mudou`): o cliente nunca recebe o PDF de um plano que não é o último gravado.
#
# A MENSAGEM GRAVA A COTAÇÃO, O BLOB E A GRAVAÇÃO (`CHAVE`, `CHAVE_DO_BLOB`, `CHAVE_DA_GRAVACAO`). `saiu?` reconhece o
# documento pelo BLOB, não pela gravação (T11 correção 3): a proposta do mesmo plano sem PDF novo sobe a gravação e mantém
# o blob (`Gravacao#pdf_de`), e o PDF já entregue continua sendo o mesmo documento. Contrato com o T12, o T13 e o T14, que
# marcam o cartão de novo só quando `saiu?` é false.
#
# O BLOB LEVA DADO PESSOAL (o nome achado pelo CPF, exceção aceita pelo produto, R-P18): vai só como anexo da mensagem do
# próprio cliente, sem legenda; o que não virou mensagem é apagado pelo varredor em 30 min (`blobs_sem_mensagem`,
# `ReapStaleRunsJob`). Com responsável na conversa vira nota privada, como o comparativo e o voucher da Bia.
class Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  Arquivo = Autonomia::Agents::Tools::EntregaDeArquivo
  TIPO_DO_CARTAO = 'cotacao_auto'.freeze
  CHAVE = 'autonomia_cotacao_auto'.freeze
  CHAVE_DA_GRAVACAO = 'autonomia_cotacao_auto_gravacao'.freeze
  CHAVE_DO_BLOB = 'autonomia_cotacao_auto_blob'.freeze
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

    # -> nil quando o cartão pode sair; senão o motivo do descarte. Sai só o PDF da gravação do cartão, que tem de ser a
    # do último PUT (`gravado`) e a do PDF guardado (`pdf`).
    def motivo_para_nao_postar(cartao, conversation)
      cotacao = cotacao_do(cartao, conversation)
      return 'cotacao_sumiu' if cotacao.nil?
      return 'plano_mudou' unless da_gravacao_atual?(cotacao, partes(cartao).last)

      'pdf_sumiu' unless ActiveStorage::Blob.exists?(id: cotacao.pdf.to_h['blob_id'])
    end

    def da_gravacao_atual?(cotacao, gravacao)
      [cotacao.gravado.to_h['gravacao'], cotacao.pdf.to_h['gravacao']].all? { |atual| atual.to_s == gravacao.to_s }
    end

    # O PDF guardado, válido para a gravação atual, já chegou ao cliente (postado, não falhou e não é nota privada: a nota
    # privada nunca sai para ele; requisito do T11 aprovado, aplicado no T12)? false sem PDF guardado.
    # Reconhece pelo blob: o mesmo plano regravado sem PDF novo mantém o blob e o PDF entregue segue valendo; outro PDF
    # (outro plano, ou PDF novo) é outro blob. O `LIKE` é a peneira (`content_attributes` em produção é JSON dentro de
    # texto); quem decide são os atributos.
    def saiu?(cotacao)
      pdf = cotacao.pdf.to_h
      return false unless pdf['blob_id'] && pdf['gravacao'] && da_gravacao_atual?(cotacao, pdf['gravacao'])

      cotacao.conversation.messages.outgoing.where(sender_type: 'AgentBot').where('content_attributes::text LIKE ?', "%#{CHAVE}%")
             .any? { |message| !message.failed? && !message.private? && da_mensagem?(message, cotacao.id, pdf['blob_id']) }
    end

    def da_mensagem?(message, cotacao_id, blob_id)
      atributos = message.content_attributes.to_h
      atributos[CHAVE].to_s == cotacao_id.to_s && atributos[CHAVE_DO_BLOB].to_s == blob_id.to_s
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
        content_attributes: @atributos.merge(CHAVE => @cotacao.id, CHAVE_DO_BLOB => blob.id, CHAVE_DA_GRAVACAO => @cotacao.pdf.to_h['gravacao'])
      )
    ).perform
  end
end
