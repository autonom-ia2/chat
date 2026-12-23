# O seguro que chegou a uma ficha só porque o e-mail era o mesmo (#4066), sem CPF na planilha ou no PDF: não dá para saber se é da
# pessoa que tem o telefone dessa ficha. Fica marcado no primeiro passo da história dele, e o agente não o mostra só pelo número
# (Carteira::ClienteDoNumero). Os outros seguros da ficha seguem como estavam, e para a corretora nada muda.
#
# - Nasce marcado quando a fonte não traz o telefone da ficha nem o CPF, também na ficha que já tem outros seguros (a família usa um
#   e-mail só) e na que ainda não tem telefone (o que ela ganhar depois pode ser de outra pessoa).
# - Trazido de novo com o telefone da ficha ou com o CPF, a marca passa a dizer qual lista ou lote confirmou, e deixa de valer.
#   Desfeita essa lista, volta a valer (`desfazer`).
# - A renovação dele nasce com a marca (`herdar`), e o CPF que o conector traz para ele não vira o CPF da ficha
#   (Carteira::Conector::PessoaDoRegistro): seria o seguro dizendo de quem é a ficha.
module Carteira::SoPeloEmail
  CHAVE = 'so_pelo_email'.freeze

  module_function

  # Depois de gravar. resultado: o de Carteira::Guardar. fonte: a importação ou a leitura. telefone (E.164) e documento: os que ela
  # traz, ou nil.
  def conferir(resultado, fonte:, telefone:, documento: nil)
    apolice = resultado.apolice
    confirmado = documento.present? || o_da_ficha?(apolice, telefone)
    return confirmar(apolice, fonte) if confirmado

    marcar(apolice) if resultado.situacao == Carteira::Guardar::NOVA
  end

  # Antes de desfazer a lista ou o lote: o que ela confirmou volta à dúvida.
  def desfazer(fonte)
    da_conta = Carteira::Apolice.where(account_id: fonte.account_id).select(:id)
    Carteira::ApoliceEvento.where(apolice_id: da_conta).where('carteira_apolice_eventos.valores ->> ? = ?', CHAVE, quem(fonte))
                           .find_each { |passo| passo.update!(valores: passo.valores.merge(CHAVE => true)) }
  end

  # nova: a apólice que nasceu na ficha de `anterior`, por causa dela.
  def herdar(nova, anterior)
    marcar(nova) if marcado?(anterior)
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

  def marcar(apolice)
    passo = apolice.eventos.order(:id).first
    passo&.update!(valores: passo.valores.to_h.merge(CHAVE => true))
  end
  private_class_method :marcar

  def confirmar(apolice, fonte)
    passo = apolice.eventos.order(:id).first
    passo.update!(valores: passo.valores.merge(CHAVE => quem(fonte))) if passo && passo.valores.to_h[CHAVE] == true
  end
  private_class_method :confirmar

  def quem(fonte) = "#{fonte.class.name}:#{fonte.id}"
  private_class_method :quem

  def o_da_ficha?(apolice, telefone)
    telefone.present? && Crm::BookingV2::PhoneLookup.candidates(telefone).include?(apolice.contact.phone_number)
  end
  private_class_method :o_da_ficha?
end
