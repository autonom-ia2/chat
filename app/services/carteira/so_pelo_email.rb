# O seguro que chegou a uma ficha só porque o e-mail era o mesmo (#4066), sem CPF na planilha ou no PDF: não dá para saber se é da
# pessoa que tem o telefone dessa ficha. Fica marcado no primeiro passo da história dele, e o agente não o mostra só pelo número
# (Carteira::ClienteDoNumero). Os outros seguros da ficha seguem como estavam, e para a corretora nada muda.
#
# - Com outro telefone na fonte: marca.
# - Sem telefone na fonte: marca só na ficha que ainda não tem outro seguro. Na que tem, o número já é de um cliente.
# - Trazido de novo com o telefone da ficha ou com o CPF: a marca sai.
module Carteira::SoPeloEmail
  CHAVE = 'so_pelo_email'.freeze

  module_function

  # Depois de gravar. resultado: o de Carteira::Guardar. telefone (E.164) e documento: os que a fonte traz, ou nil.
  def conferir(resultado, telefone:, documento: nil)
    apolice = resultado.apolice
    return marcar(apolice, false) if documento.present? || o_da_ficha?(apolice, telefone)

    marcar(apolice, true) if resultado.situacao == Carteira::Guardar::NOVA && duvida?(apolice, telefone)
  end

  # Dos seguros (relation), os marcados.
  def dos(apolices) = apolices.where(id: marcados(apolices))

  # E os que não estão.
  def fora_dos(apolices) = apolices.where.not(id: marcados(apolices))

  def marcados(apolices)
    Carteira::ApoliceEvento.where(apolice_id: apolices.select(:id))
                           .where('carteira_apolice_eventos.valores ->> ? = ?', CHAVE, 'true').select(:apolice_id)
  end
  private_class_method :marcados

  def marcar(apolice, com_duvida)
    passo = apolice.eventos.order(:id).first
    valores = passo&.valores.to_h
    return if passo.nil? || valores.key?(CHAVE) == com_duvida

    passo.update!(valores: com_duvida ? valores.merge(CHAVE => true) : valores.except(CHAVE))
  end
  private_class_method :marcar

  def o_da_ficha?(apolice, telefone)
    telefone.present? && Crm::BookingV2::PhoneLookup.candidates(telefone).include?(apolice.contact.phone_number)
  end
  private_class_method :o_da_ficha?

  def duvida?(apolice, telefone)
    return false if apolice.contact.phone_number.blank?

    outros = Carteira::Apolice.where(account_id: apolice.account_id, contact_id: apolice.contact_id).where.not(id: apolice.id)
    telefone.present? || fora_dos(outros).none?
  end
  private_class_method :duvida?
end
