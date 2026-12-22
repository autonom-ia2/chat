# IA cuida dos comentários (#3489, #4010): o comentário que estava com o dono ganha outra tentativa (CuidarPeloDono e
# CuidarDaEspera). O motivo de antes deixa de valer, e a conversa "para você" que ele já abriu serve ao motivo de agora: cada
# "Tentar de novo" não abre outra, atribuída e notificada para alguém da equipe.
module Crm::MetaAds::ComentariosIa::TrocaOMotivo
  private

  def esquecer_o_motivo
    @conversa_do_dono = @registro.conversa_do_dono(registrado)
    @registro.soltar_com_o_dono!(registrado)
  end

  # O "esperando você" do perfil em Seus posts é guardado (SeusPosts::Leitura): o comentário que acabou de ser cuidado não
  # pode voltar a ele. O privado já saiu: uma falha aqui vai para o rastreador e não impede a frase pública.
  def esquecer_a_espera
    SeusPosts::Leitura.esquecer_esperando(inbox.account, inbox.channel)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: inbox.account).capture_exception
  end

  def para_voce(motivo, recusa: {})
    codigos = recusa.compact
    opcoes = { conversation: @conversa_do_dono || @conversa.para_voce!(@comentario, care, motivo) }.merge(codigos.empty? ? {} : { recusa: codigos })
    @registro.gravar!(registrado, motivo, **opcoes)
  end
end
