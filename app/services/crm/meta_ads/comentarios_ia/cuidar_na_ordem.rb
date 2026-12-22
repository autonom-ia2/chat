# IA cuida dos comentários (#4010): o comentário novo quando já há gente esperando o limite de mensagens por hora da Meta
# (EsperaDoLimite). Ele não passa na frente de quem comentou antes: a pessoa é reservada, entra na fila, e a IA só escreve na vez
# dela (CuidarDaEspera). Sem ninguém na fila, é o motor (Cuidar) como ele é.
class Crm::MetaAds::ComentariosIa::CuidarNaOrdem < Crm::MetaAds::ComentariosIa::Cuidar
  private

  def privado(decisao)
    return super unless @comentario.from_id.present? && @comentario.post_id.present? && gente_na_frente?
    return ja_tem_privado unless @registro.reservar_pessoa!(registrado)

    esperar(decisao)
  end

  def gente_na_frente?
    Crm::MetaAds::ComentariosIa::EsperaDoLimite.gente_na_vez?(@comentario.inbox_id)
  end
end
