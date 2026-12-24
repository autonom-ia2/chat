# "Trazer minha lista" com seguros (E4, #2897): o seguro de uma linha da planilha vai para a carteira, ligado à pessoa
# da linha. Aqui a linha só é traduzida para a forma do banco (Carteira::Trazer::SeguroLido, com o tipo que a leitura
# decidiu para o ramo: Carteira::Trazer::TipoDoRamo); quem decide se a apólice é nova, a mesma ou o termo novo, e grava
# a história, é o gravador único (Carteira::Guardar), com a origem `planilha`.
#
# Roda dentro da gravação de cada linha (ContactImports::Trazer::DestinosDaLinha#aplicar), no mesmo savepoint dela: se o
# seguro não grava, a linha inteira falha e a gravação segue com as outras. A mesma planilha pode voltar quantas vezes
# for: nada duplica.
#
# A apólice que está cancelada na carteira não é alterada pela planilha (o gravador responde `cancelada`): a linha
# entra, a pessoa é trazida, e o seguro fica como estava. Essa linha não faz ninguém virar cliente.
# O que o gravador recusa (CustomExceptions::CarteiraRecusa: a apólice de outra pessoa, o termo ambíguo) a leitura já
# apontou como problema da linha (Carteira::Trazer::JaNaCarteira); se ainda assim acontecer na gravação (a carteira
# mudou entre a leitura e o "Trazer"), a linha falha e as outras seguem.
#
# A empresa só entra como segurada quando o seguro é empresarial e a gravação ligou a pessoa à empresa DA LINHA (o
# vinculador respondeu `created` ou `reused`). Fora disso o seguro fica só na pessoa.
#
# Nada daqui vai para o log: número, bem e datas só existem no banco.
class Carteira::Trazer::SeguroDaLinha
  ORIGEM = 'planilha'.freeze
  EMPRESARIAL = 'empresarial'.freeze
  DA_LINHA = %i[created reused].freeze

  # nil quando a planilha não traz seguros.
  def self.da(importacao)
    colunas = Carteira::Trazer::ColunasDeSeguro.da(importacao)
    new(importacao, colunas) if colunas
  end

  def initialize(importacao, colunas)
    @importacao = importacao
    @colunas = colunas
    @tipos = Carteira::Trazer::TipoDoRamo.new(importacao)
    @gravador = Carteira::Guardar.new(importacao.account, origem: ORIGEM, user: importacao.user, importacao: importacao,
                                                          valores: { arquivo: importacao.source_filename })
  end

  # As colunas (pela chave em extra_values) que são do seguro e não viram informação da pessoa.
  def chaves
    @colunas.chaves
  end

  # valores: as outras colunas da linha (extra_values); empresa: o que o vinculador de empresas respondeu, ou nil;
  # telefone: o que a linha traz, ou nil (Carteira::SoPeloEmail).
  # Devolve a apólice da linha (a nova ou a que já existia), ou nil quando a linha não tem um seguro inteiro ou a
  # apólice dela está cancelada na carteira.
  def gravar(contato, valores, empresa: nil, telefone: nil)
    lido = Carteira::Trazer::SeguroLido.call(@colunas.valores(valores))
    return unless lido.completo?

    dados = lido.atributos.merge(tipo: @tipos.de(lido.ramo), ramo_original: lido.ramo)
    guardado = @gravador.call(dados, contato: contato, empresa: segurada(dados[:tipo], empresa))
    Carteira::SoPeloEmail.conferir(guardado, fonte: @importacao, telefone: telefone)
    guardado.apolice unless guardado.situacao == Carteira::Guardar::CANCELADA
  end

  private

  def segurada(tipo, vinculo)
    vinculo.company if tipo == EMPRESARIAL && vinculo && DA_LINHA.include?(vinculo.status)
  end
end
