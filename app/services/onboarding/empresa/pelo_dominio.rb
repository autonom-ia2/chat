# A empresa pelo domínio do e-mail, ou pelo site que a pessoa mandou (#4087): o que o site diz, o CNPJ escrito nele e o de
# quem registrou o domínio.
class Onboarding::Empresa::PeloDominio
  Achada = Onboarding::Empresa::Achada
  Cadastro = Onboarding::Empresa::Cadastro
  DonoDoDominio = Onboarding::Empresa::DonoDoDominio
  Site = Onboarding::Empresa::Site

  MAX_CANDIDATAS = 3

  attr_reader :fontes

  # `informado`: a própria pessoa mandou este site ao responder a pergunta.
  def initialize(dominio, nome:, pessoa:, prazo:, informado: false)
    @dominio = dominio
    @nome = nome
    @pessoa = pessoa
    @prazo = prazo
    @informado = informado
    @fontes = []
  end

  # -> [:clara, [achada]], [:duvida, achadas] ou nil.
  def procurar
    ler_site_e_dono
    registros = Cadastro.ativos([*@site&.cnpjs, @dono].compact.uniq, @prazo)
    @fontes << 'cnpj' if registros.any?
    certos = registros.select { |cadastro| da_empresa?(cadastro) }.presence || Cadastro.da_pessoa(registros, @pessoa, @prazo)
    return com_cadastro(Cadastro.um_por_empresa(certos)) if certos.any?

    @site ? so_com_o_site : so_com_o_dono(registros.first)
  end

  private

  def ler_site_e_dono
    dono = @prazo.em_paralelo { @prazo.com(Cadastro::TEMPO) { |segundos| DonoDoDominio.cnpj(@dominio, segundos) } }
    @site = Site.ler(@dominio, @prazo)
    @dono = @prazo.esperar([dono]).first
    @fontes << 'site' if @site
  end

  # O CNPJ do rodapé ou do registro do domínio pode ser da agência que fez o site. É da empresa quando o nome bate, ou
  # quando o rodapé e o registro do domínio dizem o mesmo e nada no cadastro aponta outro negócio.
  def da_empresa?(cadastro)
    nome = @nome || Site.rotulo_de(@dominio)
    return true if cadastro.bate?(nome)

    no_rodape?(cadastro) && cadastro.mesma_empresa?(@dono) && !cadastro.outra_marca?(nome) && !cadastro.faz_site?
  end

  def no_rodape?(cadastro)
    @site.present? && @site.cnpjs.any? { |cnpj| cadastro.mesma_empresa?(cnpj) }
  end

  def com_cadastro(certos)
    return [:clara, [achada(certos.first, @nome)]] if certos.one? && meu?(certos.first)

    [:duvida, certos.first(MAX_CANDIDATAS).map { |cadastro| achada(cadastro, cadastro.nome || @nome) }]
  end

  # O domínio já é da pessoa; falta o nome que ela escreveu não dizer outra coisa. Sem nome, a página precisa ser do
  # próprio domínio ou o CNPJ já estar confirmado.
  def meu?(cadastro = nil)
    return cadastro.present? || @site.no_proprio_dominio? if @informado || @nome.nil?

    cadastro&.bate?(@nome) || @site&.fala_de?(@nome)
  end

  # Sem CNPJ confirmado, vale o que o site diz.
  def so_com_o_site
    return unless @site.diz_o_que_faz?

    meu? ? [:clara, [achada(nil, @nome)]] : [:duvida, [achada(nil, @site.titulo || @site.rotulo)]]
  end

  # Fora do .br ninguém diz quem registrou. O mesmo endereço em .com.br diz, e só serve se o cadastro tiver o nome da
  # empresa. Os dois podem ser de donos diferentes: por isso vira pergunta, nunca certeza.
  def do_endereco_br
    return if @dominio.end_with?(DonoDoDominio::FIM)

    rotulo = Site.rotulo_de(@dominio)
    cnpj = @prazo.com(Cadastro::TEMPO) { |segundos| DonoDoDominio.cnpj("#{rotulo}.com.br", segundos) }
    cadastro = Cadastro.ativos([cnpj].compact, @prazo).first
    return unless cadastro&.bate?(@nome || rotulo)

    @fontes << 'cnpj'
    cadastro
  end

  # O site não abriu e o dono do domínio tem outro nome: vira a pergunta, com o nome que está no cadastro. Sem nome
  # para mostrar, os dados seriam de alguém que a pessoa não teria como reconhecer.
  def so_com_o_dono(cadastro)
    cadastro ||= do_endereco_br
    [:duvida, [achada(cadastro, cadastro.nome)]] if cadastro&.nome
  end

  def achada(cadastro, nome)
    Achada.de(nome: nome, cadastro: cadastro, site: @site)
  end
end
