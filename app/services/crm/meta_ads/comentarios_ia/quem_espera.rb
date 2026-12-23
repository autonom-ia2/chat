# Cuidar dos comentários (#4059): dos comentários que ficaram com o dono (Painel, `to_see`), quais esperam por ele agora. É a régua única: a
# fila da tela a lê em cada item (`waiting`), e a lista de Seus posts conta por ela (SeusPosts::ForaDaEspera). Assim, "2 esperando você" no
# cartão são as duas pessoas que ele encontra ao abrir.
#
# Não esperam: o que passou de 7 dias (a tela o oferece à parte, com tudo em dia), o que a IA leu e não pedia resposta, com ela
# respondendo no comentário, e o que ela está lendo agora, depois do "Deixar com" ela.
class Crm::MetaAds::ComentariosIa::QuemEspera
  def initialize(cuidado)
    @cuidado = cuidado
  end

  def espera?(kind)
    case kind
    when 'older' then false
    when 'skipped' then !@cuidado&.no_comentario?
    when 'waiting' then !lendo?
    else true
    end
  end

  private

  def lendo?
    @cuidado&.status == 'on' && @cuidado.read_old_at.present? && @cuidado.read_old_at > Crm::MetaAds::ComentariosIa::Painel::ESPERA_DA_IA.ago
  end
end
