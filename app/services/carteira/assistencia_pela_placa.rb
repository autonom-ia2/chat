# O telefone da assistência do seguro de um carro, só pela placa (#4066; decisão do Rodrigo em 23/12/2026): quem está
# parado na estrada não prova quem é para saber para onde ligar. Sai a seguradora e os telefones que a apólice traz, e mais
# nada do seguro: nem número, datas, preço, franquia, nem de quem ele é.
#
# Vale o seguro de hoje. A placa é a guardada na apólice ou a escrita na descrição do carro (Carteira::BemSemPlaca). A
# apólice que ainda não foi lida entra na fila agora, e a resposta vai só com a seguradora.
class Carteira::AssistenciaPelaPlaca
  # Os traços e o espaço que Carteira::BemSemPlaca aceita no meio da placa.
  SEM_SEPARADOR = "TRANSLATE(UPPER(carteira_apolices.bem), ' -–—', '')".freeze
  # Cabe na folga que Carteira::SegurosParaOAgente::ESPACO deixa na saída da ferramenta.
  TELEFONES = 5
  NOME_MAXIMO = 50

  def initialize(account, placa)
    @account = account
    @placa = Carteira::ClienteDoNumero.placa(placa)
  end

  # -> { seguradora:, telefones: ['Guincho: 0800 000 0004'] } ou nil.
  def call
    return unless Carteira::DadosDoSegurado.placa?(@placa)

    apolice = de_hoje.find { |uma| Carteira::BemSemPlaca.new(uma).placas.include?(@placa) }
    apolice && { seguradora: apolice.seguradora, telefones: telefones(apolice) }
  end

  private

  def de_hoje
    hoje = Carteira::Selo.hoje(@account)
    valendo = Carteira::Apolice.where(account_id: @account.id, cancelado_em: nil, fim_vigencia: hoje..)
                               .where('carteira_apolices.inicio_vigencia IS NULL OR carteira_apolices.inicio_vigencia <= ?', hoje)
    valendo.where(placa: @placa).or(valendo.where("#{SEM_SEPARADOR} LIKE ?", "%#{@placa}%")).order(fim_vigencia: :desc, id: :desc)
  end

  def telefones(apolice)
    lidas = Carteira::Coberturas.de(apolice)
    Carteira::Coberturas.pedir(apolice, agora: true) if lidas.nil?
    com_telefone = Array(lidas && lidas['linhas']).select { |linha| linha['contratada'] && linha['telefone'].present? }
    com_telefone.map { |linha| "#{linha['nome'].truncate(NOME_MAXIMO)}: #{linha['telefone']}" }.uniq.first(TELEFONES)
  end
end
