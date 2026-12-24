# O link que não abre mais (#4145): na página, um toque abre o WhatsApp do segurado com a mensagem pronta e um código. Quando
# ela chega, o link novo sai sozinho, só para o número da ficha.
#
# O pedido é reconhecido pelo código, comparado inteiro, e só no WhatsApp: nos outros canais ninguém confere quem escreve. Nada
# lê o que a pessoa escreveu: sem o código, ou com o de outra pessoa, a mensagem segue o atendimento normal. A reconhecida leva
# a marca ATENDIDA antes de os outros motores a verem (Carteira::LinkDosSegurosListener): o agente e o robô da caixa não
# respondem por cima.
class Carteira::MeusSeguros::LinkNovo
  ATENDIDA = 'carteira_link_dos_seguros_id'.freeze
  PREFIXO = 'MS-'.freeze
  TAMANHO = 10
  VALIDADE = 1.day

  # O mesmo link dá sempre o mesmo código: tocar duas vezes não invalida a mensagem já escrita.
  def self.codigo!(link)
    chave = OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "meus_seguros:#{link.id}:#{link.segredo_digest}")
    codigo = "#{PREFIXO}#{chave.first(TAMANHO).upcase}"
    link.update!(codigo_digest: Carteira::LinkDosSeguros.digest(codigo), codigo_expira_em: VALIDADE.from_now)
    codigo
  end

  # Do message.created. Quase toda mensagem para na primeira linha, sem consulta.
  def self.receber!(mensagem)
    codigo = mensagem.content.to_s.split.find { |parte| parte.start_with?(PREFIXO) && parte.length == PREFIXO.length + TAMANHO }
    link = do_codigo(codigo, mensagem) if codigo
    return if link.nil?

    # Primeiro a fila: se ela falhar, a mensagem fica sem a marca e segue o atendimento normal.
    return unless Carteira::MeusSeguros::LinkNovoJob.perform_later(link.id, mensagem.id)

    # Sem callbacks: a mensagem acabou de nascer, e isto não é uma mudança dela para quem ouve.
    mensagem.update_columns(additional_attributes: mensagem.additional_attributes.to_h.merge(ATENDIDA => link.id)) # rubocop:disable Rails/SkipsModelValidations
  end

  def self.do_codigo(codigo, mensagem)
    return unless Crm::BookingV2::MeetingClient.whatsapp_inbox?(mensagem.inbox)

    link = Carteira::LinkDosSeguros.nao_cancelados.where(codigo_expira_em: Time.current..)
                                   .find_by(account_id: mensagem.account_id, contact_id: mensagem.conversation.contact_id,
                                            codigo_digest: Carteira::LinkDosSeguros.digest(codigo))
    link if link && Carteira::Acesso.liberada?(link.account)
  end
  private_class_method :do_codigo

  def self.atendida?(mensagem)
    mensagem.additional_attributes.try(:key?, ATENDIDA) || false
  end

  # Uma vez por mensagem, mesmo que o job rode de novo, também depois de um pedido mais novo. O link cancelado depois do pedido
  # não vira outro: quem responde é a equipe.
  def self.mandar!(link, mensagem)
    link.with_lock do
      next if link.codigo_mensagem_id.to_i >= mensagem.id
      next mensagem.conversation.open! if link.cancelado?

      Carteira::MeusSeguros::Envio.new(link.contact, user: nil).na_conversa(mensagem.conversation)
      link.update!(codigo_mensagem_id: mensagem.id)
    end
  end
end
