# Cuidar dos comentários (#4039): quem pediu o material e está com o dono, contado por pessoa, não por comentário. Quem comentou "TIME" e
# depois "TIME, por favor" espera uma mensagem só: na tela fica um pedido dela, e o "Mandar para todos" manda um. Fica o que resolve: o
# envio que a rede recusou e ainda tem o "Tentar de novo" para todos, depois o primeiro que o envio alcança, o primeiro que o botão do cartão
# resolve e, sem nenhum, o mais antigo.
#
# A pessoa é o id que a Meta dá a quem comentou, na rede do comentário. Sem o id (a Meta às vezes o omite), não dá para garantir um
# privado por pessoa: o comentário fica na tela, com o botão dele, e fora do "Mandar para todos".
#
# Outro comentário da mesma pessoa também conta: na fila, ela já vai receber; com o privado confirmado, já recebeu. A reserva sem
# confirmação (Crm::MetaAdsCommentPerson) pode ter saído: fica fora do "Mandar para todos", e o dono decide no cartão.
#
# Quem o dono chamou um a um, sem a IA ter lido um pedido, e saiu da fila porque o privado foi desligado também fica só com o botão do
# cartão: não pediu, e um envio para todos não é a hora de decidir por ele.
# O mesmo para quem aceitou o convite e não cabe no "para quem" do dono (AceiteDoConvite): quem abre a exceção é ele, uma por uma.
# E para quem é próximo do dono (#4009, QuemFala): com a família e os amigos, ele decide um por um.
class Crm::MetaAds::ComentariosIa::PessoasDoMaterial
  MOTIVOS = %w[material material_pending material_paused queue_off].freeze

  # linhas: as da Fonte. na_fila: os ids dos comentários que esperam a vez no limite por hora. so_no_cartao: os que o envio para todos não alcança.
  def initialize(account_id, linhas, na_fila:, so_no_cartao: [])
    @account_id = account_id
    @so_no_cartao = so_no_cartao.to_set
    @linhas = linhas.index_by { |linha| linha[:id].to_s }
    @na_fila = na_fila.filter_map { |id| pessoa(id) }.to_set
  end

  # Os itens do Painel, na mesma ordem: um pedido do material por pessoa, com `can_send_all` em quem o "Mandar para todos" alcança.
  def marcar(itens)
    escolhidos = escolhidos(itens)
    itens.filter_map do |item|
      next item.merge(can_send_all: false) unless MOTIVOS.include?(item[:kind])

      pessoa = pessoa(item[:id])
      next if pessoa && (@na_fila.include?(pessoa) || escolhidos[pessoa] != item[:id])

      do_item(item, pessoa)
    end
  end

  private

  def do_item(item, pessoa)
    reserva = pessoa && reservas[[*pessoa, @linhas[item[:id]][:post_id].to_s]]
    outro = reserva && reserva != item[:id]
    return item.merge(kind: 'already_sent', can_send_private: false, can_turn_on_private: false, can_send_all: false) if outro && recebeu?(reserva)

    item.merge(can_send_all: alcanca?(item) && pessoa.present? && !outro)
  end

  def alcanca?(item)
    item[:can_send_private] && @so_no_cartao.exclude?(item[:id])
  end

  # { [rede, pessoa] => o id do comentário que a representa }.
  def escolhidos(itens)
    itens.select { |item| (MOTIVOS.include?(item[:kind]) || recusado?(item)) && pessoa(item[:id]) }
         .group_by { |item| pessoa(item[:id]) }
         .transform_values { |dela| dela.min_by { |item| [ordem(item), @linhas[item[:id]][:momento].to_f] }[:id] }
  end

  def ordem(item)
    return 0 if recusado?(item)

    return 3 unless resolve?(item)

    @so_no_cartao.include?(item[:id]) ? 2 : 1
  end

  # Sem o "Tentar de novo" para todos, a recusa pode ser só daquele comentário: outro pedido da pessoa volta a valer.
  def recusado?(item)
    item[:kind] == 'failed' && item[:can_retry]
  end

  # Mandar, ligar o privado ou voltar a cuidar leva a mensagem a este comentário.
  def resolve?(item)
    item[:can_send_private] || item[:can_turn_on_private] || item[:kind] == 'material_paused'
  end

  def pessoa(id)
    linha = @linhas[id.to_s]
    linha && linha[:from_id].present? ? [linha[:network], linha[:from_id].to_s] : nil
  end

  # { [rede, pessoa, post] => o comentário que reservou o privado dela }.
  def reservas
    @reservas ||= Crm::MetaAdsCommentPerson.where(account_id: @account_id, from_id: @linhas.values.pluck(:from_id).compact.uniq,
                                                  post_id: @linhas.values.pluck(:post_id).map(&:to_s).uniq)
                                           .pluck(:network, :from_id, :post_id, :comment_id)
                                           .to_h { |rede, de, post, comentario| [[rede, de, post], comentario] }
  end

  def recebeu?(comment_id)
    @confirmados ||= Crm::MetaAdsCommentAction.where(account_id: @account_id, action: 'private_reply', comment_id: reservas.values)
                                              .where.not(confirmed_at: nil).pluck(:comment_id).to_set
    @confirmados.include?(comment_id)
  end
end
