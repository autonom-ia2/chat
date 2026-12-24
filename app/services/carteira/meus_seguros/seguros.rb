# Os seguros de uma ficha na página "Meus seguros" (#4145), na forma que a tela lê.
#
# Entram os da ficha, menos o que chegou a ela só pelo e-mail (Carteira::SoPeloEmail): ninguém confirmou que é da pessoa.
# O do CPF que está na ficha entra de todo jeito. É a mesma régua do agente (Carteira::FichaDoNumero).
#
# Aparece o que vale, o que vai valer e o que venceu há menos de RECENTE sem renovar, que ganha o botão de renovar. O
# cancelado, o já renovado que terminou e o que tem apólice nova na página não aparecem.
#
# O PDF que a corretora ainda não conferiu (`diferente`: Carteira::Coberturas) pode ser de outra pessoa: conta como se não
# existisse, e a tela oferece pedir a apólice.
#
# O telefone da assistência é o que está escrito na apólice (Carteira::Coberturas). Sem ele, a tela oferece pedir à
# corretora: nenhum número é inventado. O botão forte é só do que a leitura marcou como o socorro principal (SOCORRO): sem a
# marca, a página mostra cada telefone com o nome da cobertura dele, e não escolhe por ninguém.
#
# Não saem o CPF, o nascimento, a placa, o CEP, o preço nem o número da apólice.
class Carteira::MeusSeguros::Seguros
  RECENTE = 60.days
  VALE = 'vale'.freeze
  VAI_VALER = 'vai_valer'.freeze
  VENCEU = 'venceu'.freeze
  ORDEM = [VALE, VAI_VALER, VENCEU].freeze
  NOME_MAXIMO = 80
  # A marca que a leitura da apólice põe na linha do socorro principal daquele seguro (o guincho no carro, a assistência na casa).
  SOCORRO = 'socorro'.freeze
  DIGITOS = '^0-9'.freeze

  def initialize(contato)
    @contato = contato
    @hoje = Carteira::Selo.hoje(contato.account)
  end

  # Todos os que podem ser desta pessoa, também os antigos (relation).
  def da_ficha
    todos = Carteira::Apolice.where(account_id: @contato.account_id, contact_id: @contato.id)
    sem_duvida = Carteira::SoPeloEmail.fora_dos(todos)
    documento = Relacionamentos::Documentos.new(@contato.account).ler(@contato)&.valor
    documento ? sem_duvida.or(todos.where(dono_documento: documento)) : sem_duvida
  end

  def vazio? = apolices_na_tela(da_ficha).empty?

  # apolices: os que a página pode mostrar (relation), dentro de `da_ficha`.
  def na_tela(apolices)
    atuais = apolices_na_tela(apolices)
    renovados = ids_renovados(atuais)
    atuais.map { |apolice| linha(apolice).merge(renovado: renovados.include?(apolice.id)) }
  end

  # O seguro com PDF, só se ele está na página agora.
  def com_pdf(apolices, id)
    apolices_na_tela(apolices).find { |apolice| apolice.id == id.to_i && pdf?(apolice) }
  end

  private

  def apolices_na_tela(apolices)
    atuais = apolices.where(cancelado_em: nil, fim_vigencia: (@hoje - RECENTE)..).with_attached_pdf.to_a
    renovados = ids_renovados(atuais)
    atuais.reject { |apolice| situacao(apolice) == VENCEU && renovados.include?(apolice.id) }
          .sort_by { |apolice| [ORDEM.index(situacao(apolice)), apolice.fim_vigencia, apolice.id] }
  end

  # Os ids dos que já foram renovados: a tela não pede para renovar de novo.
  def ids_renovados(apolices)
    apolices.filter_map(&:apolice_anterior_id) + apolices.select(&:renovado_em).map(&:id)
  end

  def pdf?(apolice)
    apolice.pdf.attached? && Carteira::Coberturas.de(apolice).to_h['diferente'].blank?
  end

  def situacao(apolice)
    return VENCEU if apolice.fim_vigencia < @hoje

    apolice.inicio_vigencia && apolice.inicio_vigencia > @hoje ? VAI_VALER : VALE
  end

  def linha(apolice)
    { id: apolice.id, tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora,
      bem: Carteira::BemSemPlaca.new(apolice).texto, situacao: situacao(apolice), comeca: apolice.inicio_vigencia&.iso8601,
      termina: apolice.fim_vigencia.iso8601, dias: Carteira::Selo.dias(apolice, hoje: @hoje), temPdf: pdf?(apolice),
      assistencia: assistencia(apolice) }
  end

  # Um por número, com o nome de todas as coberturas que o usam, sem cortar: a que falta pode ser a que a pessoa procura. O que
  # atende mais coberturas vem primeiro: é a central. Só um é o principal.
  def assistencia(apolice)
    todos = telefones_da(apolice)
    principal = todos.find { |item| item[:socorro] }&.fetch(:numero)
    todos.group_by { |item| item[:numero] }.sort_by.with_index { |(_, iguais), ordem| [-iguais.size, ordem] }.map do |numero, iguais|
      { nome: iguais.pluck(:nome).uniq.join(', '), telefone: iguais.first[:telefone], principal: numero == principal }
    end
  end

  def telefones_da(apolice)
    linhas = Array(Carteira::Coberturas.de(apolice).to_h['linhas'])
    linhas.select { |linha| linha['contratada'] }.flat_map { |linha| telefones(linha) }
  end

  # "4004-1234/0800 000 0004" são dois.
  def telefones(linha)
    linha['telefone'].to_s.split('/').map(&:strip).filter_map do |telefone|
      numero = telefone.delete(DIGITOS)
      { nome: linha['nome'].to_s.truncate(NOME_MAXIMO), telefone: telefone, numero: numero, socorro: linha[SOCORRO] == true } if numero.present?
    end
  end
end
