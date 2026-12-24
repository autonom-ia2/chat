# O cadastro público de um CNPJ, para o primeiro acesso (#4087). Usa a fonte grátis que a plataforma já tem (com cache de
# 1 dia), que não traz sócio, telefone nem e-mail.
class Onboarding::Empresa::Cadastro
  Prontas = Autonomia::FerramentasProntas
  Nome = Onboarding::Empresa::Nome
  Normalization = Autonomia::Prospecting::Research::Normalization
  INDIVIDUAL = 'EMPRESARIO'.freeze
  ATIVA = 'ATIVA'.freeze
  TEMPO = 3
  # Começo do CNAE de quem faz e hospeda site: tecnologia, portais, publicidade e design.
  FAZ_SITE = %w[62 63 73 7410].freeze

  # -> Cadastro, ou nil quando o CNPJ não existe. Falha de fonte levanta (quem chama trata pelo Prazo).
  def self.ler(cnpj, segundos)
    fonte = Prontas::Fontes::Cnpj::FONTE
    cliente = Prontas::ClienteHttp.new(hosts: fonte.hosts, prazo_final: Prontas::ClienteHttp.agora + segundos)
    dados = Prontas::Apoio.new(fonte, cliente).dados('empresa', { 'cnpj' => cnpj })
    dados && new(cnpj, dados)
  end

  # Os que existem e estão ativos, lidos ao mesmo tempo.
  def self.ativos(cnpjs, prazo)
    prazo.juntos(cnpjs) { |cnpj| prazo.com(TEMPO) { |segundos| ler(cnpj, segundos) } }.select(&:ativa?)
  end

  # Matriz e filiais viram uma só, a matriz na frente.
  def self.um_por_empresa(registros)
    registros.sort_by { |cadastro| cadastro.matriz? ? 0 : 1 }.uniq(&:raiz)
  end

  # As empresas em que a pessoa que criou a conta é sócia.
  def self.da_pessoa(registros, pessoa, prazo)
    return [] if pessoa.blank?

    prazo.juntos(registros) { |cadastro| prazo.ate(TEMPO) { cadastro if da_pessoa?(cadastro.cnpj, pessoa) } }
  end

  # Só a resposta sai daqui: nome de sócio não é guardado, mostrado nem registrado.
  def self.da_pessoa?(cnpj, pessoa)
    empresa = Autonomia::Prospecting::Research::Registry.fetch(cnpj)
    return false if empresa.failed?

    empresa.qsa.any? { |socio| socio.natural_person? && Nome.mesma_pessoa?(pessoa, socio.name) }
  end

  attr_reader :cnpj

  def initialize(cnpj, dados)
    @cnpj = cnpj
    @dados = dados
  end

  def ativa?
    @dados['situacao'] == ATIVA
  end

  # Matriz e filiais têm os mesmos 8 primeiros dígitos.
  def raiz
    cnpj.first(8)
  end

  def mesma_empresa?(outro_cnpj)
    outro_cnpj.to_s.first(8) == raiz
  end

  def matriz?
    cnpj[8, 4] == '0001'
  end

  def bate?(nome)
    [@dados['nome_fantasia'], @dados['razao_social']].compact.any? { |oficial| Nome.bate?(nome, oficial) }
  end

  # O nome fantasia é de outro negócio? Sem nome fantasia, não dá para dizer.
  def outra_marca?(nome)
    @dados['nome_fantasia'].present? && !Nome.bate?(nome, @dados['nome_fantasia'])
  end

  # É o ramo de quem faz site para os outros?
  def faz_site?
    @dados.dig('atividade_principal', 'codigo').to_s.start_with?(*FAZ_SITE)
  end

  # A razão social de empresário individual é o nome da pessoa (às vezes com o CPF): nunca aparece.
  def nome
    Nome.para_mostrar(@dados['nome_fantasia'] || (@dados['razao_social'] unless individual?)).presence
  end

  def atividade
    @dados.dig('atividade_principal', 'descricao')
  end

  # O cadastro manda "SAO PAULO"; o nome com acento vem da tabela dos municípios.
  def cidade
    return if @dados['cidade'].blank?

    Prontas::Municipios.buscar(uf, @dados['cidade'])&.nome || Nome.para_mostrar(@dados['cidade'])
  end

  def uf
    @dados['uf']
  end

  private

  # Sem a natureza jurídica não dá para saber: vale como individual.
  def individual?
    natureza = Normalization.key(@dados['natureza_juridica'])
    natureza.empty? || natureza.start_with?(INDIVIDUAL)
  end
end
