# UM PROCESSO JUDICIAL, UMA GARANTIA (#4061). A chave das judiciais é a empresa e o processo: modalidade, ação e quem recebe não entram nela.
# Por isso, achar uma emissão com a mesma chave não quer dizer que ela seja a garantia que o cliente pede agora: quem lê a emissão pergunta
# aqui. O que é do mesmo processo e não é a mesma garantia fica com a equipe.
module Autonomia::Agents::Tools::Native::SeguroGarantia::UmaPorProcesso
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  Emissao = Autonomia::Agents::EmissaoDeGarantia
  JUDICIAIS = Autonomia::Seguradoras::Akad::PedidoDeCotacao::JUDICIAIS.keys.freeze

  module_function

  def judicial?(cotacao)
    JUDICIAIS.include?(cotacao&.cotacao&.dig('garantia', 'modalidade'))
  end

  # A emissão é de uma garantia judicial? Pelo código da Akad quando a cotação já não existe.
  def emissao_judicial?(emissao)
    judicial?(emissao.cotacao) || Autonomia::Seguradoras::Akad::PedidoDeCotacao::JUDICIAIS.value?(emissao.proposta['operacao'])
  end

  # A cotação é da garantia que foi à emissão com a cotação `origem`? Sem a origem (apagada), a judicial não tem como saber.
  def mesma?(cotacao, origem)
    origem ? SeguroGarantia::OutraGarantia.mesma?(cotacao, origem) : !judicial?(cotacao)
  end

  # Já se sabe que a emissão desta cotação não sai sem a equipe?
  def com_a_equipe?(cotacao)
    outra_emitida?(cotacao) || mesma_divida?(cotacao)
  end

  # Nesta conversa, outra garantia com a mesma chave (na judicial, do mesmo processo) já foi à emissão. A de outra conversa não é contada
  # a quem fala nesta: ela só aparece na hora de emitir.
  def outra_emitida?(cotacao)
    da_conversa = Emissao.where(account_id: cotacao.account_id, conversation_id: cotacao.conversation_id).where.not(estado: Emissao::PREPARANDO)
    do_alcance(da_conversa, cotacao.chave_da_garantia, judicial: judicial?(cotacao)).any? { |emissao| !mesma?(cotacao, emissao.cotacao) }
  end

  # A mesma CDA ou o mesmo auto de infração já foi cotado ou emitido na conta com outro número de processo: o administrativo e o judicial são números
  # diferentes do mesmo débito, e o modelo pode não ligar um ao outro.
  def mesma_divida?(cotacao)
    documento = SeguroGarantia::ChavesDaGarantia.do_documento(cotacao.chave_da_garantia)
    cotacao.cotacao.dig('garantia', 'dividas').to_a.any? do |divida|
      chaves_da_divida(cotacao.account_id, divida).any? { |chave| SeguroGarantia::ChavesDaGarantia.do_documento(chave) != documento }
    end
  end

  # Na emissão também: ela fica quando a conversa e a cotação são apagadas.
  def chaves_da_divida(account_id, divida)
    procurada = [divida].to_json
    Cotacao.where(account_id: account_id).where("cotacao -> 'garantia' -> 'dividas' @> ?", procurada).pluck(:chave_da_garantia) +
      Emissao.where(account_id: account_id).where("proposta -> 'dividas' @> ?", procurada).pluck(:chave_da_garantia)
  end

  # Os registros desta garantia: nas judiciais, todos os do processo, com qualquer nome.
  def do_alcance(registros, chave, judicial:)
    judicial ? SeguroGarantia::ChavesDaGarantia.do_mesmo_documento(registros, chave) : registros.where(chave_da_garantia: chave)
  end
end
