# O seguro que chegou a uma ficha só porque o e-mail era o mesmo (#4066), sem CPF na planilha ou no PDF: não dá para saber se é da
# pessoa que tem o telefone dessa ficha. Fica marcado no primeiro passo da história dele, e o agente não o mostra só pelo número
# (Carteira::ClienteDoNumero). Os outros seguros da ficha seguem como estavam, e para a corretora nada muda.
#
# - Fonte com outro telefone ou sem telefone: marca, também na ficha que já tem outros (a família usa um e-mail só).
# - Trazido de novo com o telefone da ficha ou com o CPF: a marca sai.
# - A renovação dele nasce com a marca (`herdar`), e o CPF que o conector traz para ele não vira o CPF da ficha
#   (Carteira::Conector::PessoaDoRegistro): seria o seguro dizendo de quem é a ficha.
module Carteira::SoPeloEmail
  CHAVE = 'so_pelo_email'.freeze

  module_function

  # Depois de gravar. resultado: o de Carteira::Guardar. telefone (E.164) e documento: os que a fonte traz, ou nil.
  def conferir(resultado, telefone:, documento: nil)
    apolice = resultado.apolice
    return marcar(apolice, false) if documento.present? || o_da_ficha?(apolice, telefone)

    marcar(apolice, true) if resultado.situacao == Carteira::Guardar::NOVA && apolice.contact.phone_number.present?
  end

  # nova: a apólice que nasceu na ficha de `anterior`, por causa dela.
  def herdar(nova, anterior)
    marcar(nova, true) if marcado?(anterior)
  end

  def marcado?(apolice) = dos(Carteira::Apolice.where(id: apolice.id)).exists?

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
end
