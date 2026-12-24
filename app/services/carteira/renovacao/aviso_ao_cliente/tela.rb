# O cartão "Lembrar o cliente no WhatsApp" de "Ajustar renovações" (#4143): se está ligado, por qual WhatsApp, os textos como o
# cliente os recebe e o que impede de sair agora.
# - `caiu`: o WhatsApp escolhido desconectou. `emAnalise` e `recusado`: a Meta ainda confere, ou não aceitou, os modelos.
# - `botoes`: os que vão embaixo do modelo do WhatsApp oficial.
# - `nestaSemana`: quantos seguros entram no lembrete até daqui a 7 dias, com a régua de quem recebe.
# - `autorizacao`: o que falta autorizar no WhatsApp oficial, com o preço, o texto da autorização e a versão dele, se quem
#   pede pode autorizar (`pode`) e se alguém já pediu (`pedida`); nula quando não falta.
#
# Sem linha de ajustes, a conta vem desligada e com o WhatsApp que seria usado. Só lê: não fala com a Meta.
class Carteira::Renovacao::AvisoAoCliente::Tela
  Aviso = Carteira::Renovacao::AvisoAoCliente
  Custo = Whatsapp::Templates::AvisoDeConsentimento
  EXEMPLO_DE_LEMBRETES = 100

  def initialize(config, pode_autorizar:)
    @config = config
    @account = config.account
    @pode_autorizar = pode_autorizar
  end

  def call
    { ligado: ligado?, caixaId: caixa&.id, caixas: caixas.map { |inbox| { id: inbox.id, nome: inbox.name } }, mensagens: mensagens,
      botoes: botoes, nestaSemana: nesta_semana, caiu: caixa.present? && Aviso.caiu?(caixa), autorizacao: autorizacao }.merge(na_meta)
  end

  private

  def ligado?
    @config.aviso_ligado_em.present?
  end

  def caixas
    @caixas ||= Aviso.caixas(@account)
  end

  def caixa
    @caixa ||= Aviso.caixa(@config, caixas)
  end

  def mensagens
    fim = Carteira::Selo.hoje(@account) + Aviso::MARCOS.keys.max
    Aviso::MARCOS.keys.map { |dias| { dias: dias, texto: Aviso::Texto.exemplo(dias, @account, fim) } }
  end

  def botoes
    oficial? ? Whatsapp::Templates::Finalidades::RenovacaoAviso::BOTOES.pluck(:texto) : []
  end

  def nesta_semana
    ligado? ? Aviso::Destinatarios.new(@config).nesta_semana : 0
  end

  def oficial?
    caixa.present? && Aviso.oficial?(caixa)
  end

  def marca
    return @marca if defined?(@marca)

    @marca = Aviso::Modelos.falta_autorizar(caixa)
  end

  def na_meta
    situacao = Aviso::Modelos.situacao(caixa, @config) if ligado? && oficial? && marca.nil?
    { emAnalise: situacao == :em_analise, recusado: situacao == :recusados }
  end

  def autorizacao
    return if marca.nil?

    { marca: marca, preco: Custo.dinheiro(Custo.preco(marca), casas: 4, sem_zeros: true), lembretes: EXEMPLO_DE_LEMBRETES,
      exemplo: Custo.dinheiro(Custo.preco(marca) * EXEMPLO_DE_LEMBRETES, casas: 2, sem_zeros: false),
      texto: Custo.texto(marca, 'ligar'), versao: Custo::VERSAO, pode: @pode_autorizar, pedida: Aviso::PedirAutorizacao.pedida?(@config) }
  end
end
