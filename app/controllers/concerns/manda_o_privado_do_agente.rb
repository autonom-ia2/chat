# Cuidar dos comentários (#3489): o botão "Mandar o privado do agente" no comentário que ficou com o dono, igual no post
# (SeusPostsCuidadoController) e no anúncio (Crm::MetaAdsCuidadoController). Quem inclui tem `painel`, `alvo` e `AUDIT_ACTION`, e
# confere a chave de mudar o cuidado antes (before_action :ensure_manage nas ações daqui): é o cuidado que manda, não a pessoa, e quem só
# vê não manda.
#
# POST .../cuidado/comentarios/:comment_id/privado → 202 { queued: true }. O envio é do job (MandarPrivadoJob); a tela lê o
# Painel depois. Recusa: 422 { error: code }, com o código do Painel::Error que a tela explica.
module MandaOPrivadoDoAgente
  # Só o que o servidor faz aqui: pedir. O resultado do envio é o comentário que o Painel mostra depois.
  def mandar_privado
    painel.mandar_privado!(params[:comment_id].to_s)
    auditar_o_privado!('action' => 'send_private', 'comment_id' => params[:comment_id].to_s)
    render json: { queued: true }, status: :accepted
  end

  # #4010: POST .../cuidado/mandar_de_novo → 202 { queued: n }. Todas as pessoas que o Instagram recusou, de uma vez.
  def mandar_de_novo
    quantas = painel.mandar_de_novo!
    auditar_o_privado!('action' => 'retry_private', 'count' => quantas)
    render json: { queued: quantas }, status: :accepted
  end

  # #4039: POST .../cuidado/mandar_a_quem_pediu → 202 { queued: n }. Todas as pessoas que pediram o material e ainda podem receber.
  def mandar_a_quem_pediu
    quantas = painel.mandar_a_quem_pediu!
    auditar_o_privado!('action' => 'send_private_to_all', 'count' => quantas)
    render json: { queued: quantas }, status: :accepted
  end

  # #4039: POST .../cuidado/promessa → { promises: true | false }. O post promete mandar algo a quem comentar?
  def promessa
    render json: Crm::MetaAds::ComentariosIa::Promessa.new(account: Current.account, fonte: fonte).call
  end

  private

  # Quem pediu, onde e qual comentário, nunca o texto: o do comentário é de terceiro e o da mensagem é o do cuidado.
  def auditar_o_privado!(o_que)
    Audited.audit_class.create!(
      auditable: Current.account, user: Current.user, action: self.class::AUDIT_ACTION,
      audited_changes: rede_na_auditoria.merge(alvo.slice('perfil', 'post_id', 'ad_id'))
                                        .merge(o_que)
    )
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end

  # Como as outras linhas de cada tela: `network` no post, `networks` no anúncio.
  def rede_na_auditoria
    alvo['kind'] == 'post' ? { 'network' => alvo['networks']&.first } : alvo.slice('networks')
  end
end
