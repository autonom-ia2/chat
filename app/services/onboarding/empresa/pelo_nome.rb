# A empresa só pelo nome, para quem usa e-mail de provedor (#4087): o site com o nome dela no endereço e, com `paga`, a
# busca por nome. Nome igual não prova nada: só é clara quando a pessoa está no quadro da empresa.
class Onboarding::Empresa::PeloNome
  Achada = Onboarding::Empresa::Achada
  BuscaPaga = Onboarding::Empresa::BuscaPaga
  Cadastro = Onboarding::Empresa::Cadastro
  Nome = Onboarding::Empresa::Nome
  Site = Onboarding::Empresa::Site

  TEMPO_DO_PALPITE = 3
  FINAIS = %w[com.br com].freeze
  MAX_CANDIDATAS = 3

  attr_reader :fontes

  def initialize(nome, pessoa:, prazo:, paga: false)
    @nome = nome
    @pessoa = pessoa
    @prazo = prazo
    @paga = paga
    @fontes = []
  end

  # -> [:clara, [achada]], [:duvida, achadas] ou nil.
  def procurar
    achadas = do_palpite.presence || da_busca_paga
    return if achadas.empty?

    minhas = Cadastro.um_por_empresa(Cadastro.da_pessoa(achadas.keys, @pessoa, @prazo))
    return [:clara, [Achada.de(nome: @nome, cadastro: minhas.first, site: achadas[minhas.first])]] if minhas.one?

    [:duvida, achadas.first(MAX_CANDIDATAS).map { |cadastro, site| Achada.de(nome: cadastro.nome || @nome, cadastro: cadastro, site: site) }]
  end

  private

  # { cadastro => site } dos sites que têm o nome da empresa no endereço e o CNPJ dela na página.
  def do_palpite
    achadas = sites_com_o_nome.flat_map do |site|
      Cadastro.ativos(site.cnpjs, @prazo).select { |cadastro| cadastro.bate?(@nome) }.map { |cadastro| [cadastro, site] }
    end
    @fontes.push('site', 'cnpj') if achadas.any?
    achadas.uniq { |cadastro, _site| cadastro.raiz }.to_h
  end

  def sites_com_o_nome
    colado = Nome.colado(@nome)
    return [] if colado.length < Nome::MENOR_COMECO

    @prazo.juntos(FINAIS) { |final| Site.ler("#{colado}.#{final}", @prazo, segundos: TEMPO_DO_PALPITE) }
  end

  def da_busca_paga
    return {} unless @paga && BuscaPaga.disponivel?

    @fontes << 'busca_paga'
    cnpjs = @prazo.ate(BuscaPaga::TEMPO) { BuscaPaga.cnpjs(@nome) }
    Cadastro.um_por_empresa(Cadastro.ativos(Array(cnpjs), @prazo)).index_with { nil }
  end
end
