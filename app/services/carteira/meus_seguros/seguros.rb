# Os seguros de uma ficha na página "Meus seguros" (#4145), na forma que a tela lê.
#
# Entram os da ficha, menos o que chegou a ela só pelo e-mail (Carteira::SoPeloEmail): ninguém confirmou que é da pessoa.
# O do CPF que está na ficha entra de todo jeito. É a mesma régua do agente (Carteira::FichaDoNumero).
#
# Aparece o que vale, o que vai valer e o que venceu há menos de RECENTE sem renovar, que ganha o botão de renovar. O
# cancelado, o já renovado que terminou e o que tem apólice nova na página não aparecem.
#
# O PDF pode ser de outra pessoa, ou trazer a apólice dela junto. Quem diz se ele pode sair é Carteira::Coberturas.motivo_do_pdf, a
# mesma regra do agente; quando não pode, conta como se não existisse, e a tela oferece pedir a apólice. O que ainda não foi lido
# passa na frente da fila (`pedir_leituras`) e aparece quando a leitura diz que é só dele; `lendo` faz a página se atualizar sozinha.
# Sem a leitura (a conta não tem, ela desistiu, ou leu antes de conferir isso), vale o que a corretora guardou, menos o arquivo
# que também está no seguro de outro CPF.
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
  FORA_DO_TELEFONE = '^0-9 .()+–-'.freeze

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
    pedir_leituras(apolices)
    atuais = apolices_na_tela(apolices)
    renovados = ids_renovados(atuais)
    atuais.map { |apolice| linha(apolice).merge(renovado: renovados.include?(apolice.id)) }
  end

  # O seguro com PDF, só se ele está na página agora. O PDF que a corretora trocou com a página aberta também espera a leitura.
  def com_pdf(apolices, id)
    apolice = apolices_na_tela(apolices).find { |uma| uma.id == id.to_i }
    return if apolice.nil?

    ler_ja([apolice])
    apolice if pdf?(apolice, lendo?(apolice))
  end

  # O PDF que chegou agora: uma leitura por PDF, a mesma da rotina (Carteira::Coberturas), também no que venceu há pouco e ainda
  # aparece. A que desistiu não é pedida de novo daqui: o PDF voltaria a sumir a cada visita.
  def pedir_leituras(apolices) = ler_ja(apolices_na_tela(apolices))

  private

  def ler_ja(na_tela)
    faltam = na_tela.select { |apolice| apolice.pdf.attached? && falta_ler?(apolice) }
    faltam.each { |apolice| Carteira::Coberturas.pedir(apolice, agora: true) unless Carteira::Coberturas.desistiu?(apolice) }
  end

  # A leitura guarda as coberturas antes de dizer se o arquivo é só dele: a que parou no meio há pouco continua. A que leu só as
  # coberturas faz tempo é de antes desta conferência, e não é paga de novo daqui.
  def falta_ler?(apolice)
    return true if Carteira::Coberturas.de(apolice).nil?

    !Carteira::Coberturas.completa?(apolice) && apolice.coberturas_pedidas_em&.after?(Carteira::Coberturas::PERDIDA.ago)
  end

  # Pedida há pouco, ou rodando agora, ainda que pedida há dias: a trava é a de Carteira::LerCoberturasJob.
  def lendo?(apolice)
    Carteira::Coberturas.lendo?(apolice) ||
      Redis::LockManager.new.locked?("carteira:coberturas:lendo:#{apolice.id}:#{apolice.pdf.blob_id}")
  end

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

  # lendo: perguntado uma vez só por seguro. Sem o PDF por causa da leitura, a tela precisa saber que ele ainda vem.
  def pdf?(apolice, lendo)
    motivo = Carteira::Coberturas.motivo_do_pdf(apolice)
    return motivo.nil? unless motivo == Carteira::Coberturas::PDF_NAO_LIDO

    !lendo && !Carteira::Coberturas.tambem_de_outra_pessoa?(apolice) && !recusou_agora?(apolice)
  end

  # A leitura pode ter terminado depois que o seguro foi carregado: vale o que ela gravou.
  def recusou_agora?(apolice)
    agora = Carteira::Apolice.find_by(id: apolice.id)
    agora.nil? || [nil, Carteira::Coberturas::PDF_NAO_LIDO].exclude?(Carteira::Coberturas.motivo_do_pdf(agora))
  end

  def situacao(apolice)
    return VENCEU if apolice.fim_vigencia < @hoje

    apolice.inicio_vigencia && apolice.inicio_vigencia > @hoje ? VAI_VALER : VALE
  end

  def linha(apolice)
    lendo = lendo?(apolice)
    { id: apolice.id, tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora,
      bem: Carteira::BemSemPlaca.new(apolice).texto, situacao: situacao(apolice), comeca: apolice.inicio_vigencia&.iso8601,
      termina: apolice.fim_vigencia.iso8601, dias: Carteira::Selo.dias(apolice, hoje: @hoje), temPdf: pdf?(apolice, lendo),
      lendo: lendo, assistencia: assistencia(apolice) }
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

  # A apólice escreve do jeito dela: "4004-1234/0800 000 0004" são dois, e em "0800 000 0004 (24 horas)" o 24 não é do número. O
  # que não tem forma de telefone fica de fora: melhor pedir à corretora do que ligar para o lugar errado.
  def telefones(linha)
    trechos = linha['telefone'].to_s.squish.tr(FORA_DO_TELEFONE, '/').split('/')
    trechos.flat_map { |trecho| so_os_telefones(trecho.split) }.map do |telefone|
      { nome: linha['nome'].to_s.truncate(NOME_MAXIMO), telefone: telefone, numero: telefone.delete(DIGITOS), socorro: linha[SOCORRO] == true }
    end
  end

  # O começo que é um telefone inteiro, e o que vier depois dele do mesmo jeito. Vale primeiro o que termina onde outro começa: em
  # "3333-4444 – (11) 3000-0004" e em "3333-4444 11 3000-0004" o 11 não é do primeiro. Senão, o mais longo.
  def so_os_telefones(partes)
    partes = partes.drop_while { |parte| parte.delete(DIGITOS).empty? }
    antes_de_outro, no_meio = (1..partes.size).partition { |tamanho| comeca_outro?(partes[tamanho], partes[tamanho - 1]) }
    quantas = [*antes_de_outro, *no_meio.reverse].find { |tamanho| telefone?(partes.first(tamanho).join.delete(DIGITOS)) }
    quantas ? [partes.first(quantas).join(' '), *so_os_telefones(partes.drop(quantas))] : []
  end

  # Depois do fim de um número (quatro ou mais juntos), um grupo curto é o DDD do próximo, ou o 24 de "24h".
  def comeca_outro?(parte, anterior)
    return true if parte.nil? || parte.start_with?('(', '+', '-', '–')

    parte.delete(DIGITOS).length < 4 && anterior.split('-').last.to_s.delete(DIGITOS).length >= 4
  end

  # 4004-1234; celular sem DDD; 0800 ou com o zero na frente; com DDD, que nunca termina em zero; com o 55.
  def telefone?(numero)
    case numero.length
    when 8 then !numero.start_with?('0')
    when 9 then numero.start_with?('9')
    when 10, 11 then numero.start_with?('0') || com_ddd?(numero)
    when 12, 13 then numero.start_with?('55') && com_ddd?(numero.delete_prefix('55'))
    else false
    end
  end

  def com_ddd?(numero)
    numero[0] != '0' && numero[1] != '0' && (numero.length == 11 ? numero[2] == '9' : numero[2].between?('2', '5'))
  end
end
