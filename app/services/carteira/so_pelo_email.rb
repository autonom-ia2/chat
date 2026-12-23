# O seguro que chegou a uma ficha só porque o e-mail era o mesmo (#4066): a planilha ou o PDF não traziam o telefone dela, nem um
# CPF que a achasse. A ficha continua sendo da pessoa para a corretora. Para o agente, o número dessa ficha não basta para dizer
# de quem é o seguro, e ele pede o CPF uma vez (Carteira::ClienteDoNumero). Fica no primeiro passo da história do seguro.
module Carteira::SoPeloEmail
  CHAVE = 'so_pelo_email'.freeze

  module_function

  # A ficha achada pelo e-mail já tinha telefone, e não é o que a fonte traz (`telefone`: E.164, ou nil)?
  def outro_telefone?(pessoa, telefone)
    pessoa.phone_number.present? && Crm::BookingV2::PhoneLookup.candidates(telefone).exclude?(pessoa.phone_number)
  end

  # Só no seguro que nasceu agora: o que já estava na ficha foi posto nela de outro jeito.
  def marcar(resultado)
    return unless resultado.situacao == Carteira::Guardar::NOVA

    passo = resultado.apolice.eventos.order(:id).first
    passo.update!(valores: passo.valores.to_h.merge(CHAVE => true))
  end

  # Algum destes seguros (relation) chegou assim?
  def algum?(apolices)
    Carteira::ApoliceEvento.where(apolice_id: apolices.select(:id)).exists?(['carteira_apolice_eventos.valores ->> ? = ?', CHAVE, 'true'])
  end
end
