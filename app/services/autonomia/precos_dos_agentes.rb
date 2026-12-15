# OS PREÇOS DOS AGENTES COBRADOS (#3719, decisões 2 e 17): o preço por mês, os dias grátis e o interruptor da oferta
# de cada agente (o Agente de Cotação e os contratados do catálogo), por instalação. O leitor único: a oferta, a faixa,
# o aceite e a página "Preços dos agentes" do super admin leem daqui.
#
# A configuração da instalação `AUTONOMIA_PRECOS_DOS_AGENTES` é um JSON por agente, só com o que mudou do padrão:
#   { "agente_de_cotacao": { "preco_mensal_centavos": 49700, "dias_gratis": 7, "oferta_ligada": true } }
# Campo ausente ou inválido vale o padrão do código (o do contratado mora em `Contratados::MODELOS`). A moeda não é
# editável. Sem Redis ou banco para ler a configuração, valem os padrões.
#
# Preço 0 é válido e quer dizer SEM COBRANÇA ENQUANTO ZERADO (decisão do Rodrigo, 12/12, "Só enquanto zerado"): a
# conta que começa com o 0 grava o plano com preço 0 e fica como liberada (`Contratados::Gratis.estado`), sem contagem,
# sem pausa e sem janela de aceite. Quando a instalação sai do 0, esses planos passam a valer o preço e os dias da
# instalação daquele momento, com os dias grátis contados dali (`PlanosDeAgente::SaidaDoZero`).
#
# Este é o preço de QUEM AINDA NÃO COMEÇOU. A conta que começou tem o preço e os dias gravados no plano
# (`Autonomia::PlanoDeAgente`), que não mudam com a configuração.
#
# A oferta (decisão 17): desligada, nenhuma conta nova vê a oferta daquele agente; quem já começou segue normal. O
# Agente de Cotação nasce desligado (a oferta é nova e entra com o OK do Rodrigo); os contratados nascem ligados,
# porque o catálogo já os oferece hoje a quem tem a flag do modelo.
module Autonomia::PrecosDosAgentes
  CONFIG = 'AUTONOMIA_PRECOS_DOS_AGENTES'.freeze
  AGENTE_DE_COTACAO = Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO
  PADRAO_DA_COTACAO = { preco_mensal_centavos: 49_700, dias_gratis: 7, moeda: 'BRL', oferta_ligada: false }.freeze
  # #3912 (decisão 5 do Rodrigo, 15/12): R$ 47,00 por mês depois de 7 dias grátis. A oferta nasce desligada, como a da
  # Cotação: ligar é o interruptor da página "Preços dos agentes".
  PROSPECCAO = Autonomia::PlanoDeAgente::PROSPECCAO
  PADRAO_DA_PROSPECCAO = { preco_mensal_centavos: 4_700, dias_gratis: 7, moeda: 'BRL', oferta_ligada: false }.freeze
  # Os limites: o teto da coluna inteira do plano (R$ 21.474.836,47) e dez anos de dias grátis. Acima deles vale o
  # padrão, para nenhum valor lido estourar a gravação do plano.
  TETO_CENTAVOS = 2_147_483_647
  TETO_DIAS = 3650
  ERROS_DA_LEITURA = [Redis::BaseError, RedisClient::Error, ConnectionPool::TimeoutError, ActiveRecord::ActiveRecordError,
                      JSON::ParserError].freeze

  Preco = Data.define(:agente, :preco_mensal_centavos, :dias_gratis, :moeda, :oferta_ligada) do
    def oferta_ligada?
      oferta_ligada
    end
  end

  module_function

  # -> o Preco do agente (uma das chaves de `Autonomia::PlanoDeAgente.agentes`). Agente fora da lista: KeyError.
  # `configuracao`: o JSON da instalação já lido (`ler`); sem ele, o de agora.
  def de(agente, configuracao = configurado)
    chave = agente.to_s
    base = padrao(chave)
    gravado = configuracao.fetch(chave, {})
    gravado = {} unless gravado.is_a?(Hash)

    Preco.new(agente: chave,
              preco_mensal_centavos: inteiro(gravado['preco_mensal_centavos'], maximo: TETO_CENTAVOS) || base.fetch(:preco_mensal_centavos),
              dias_gratis: inteiro(gravado['dias_gratis'], maximo: TETO_DIAS) || base.fetch(:dias_gratis),
              moeda: base.fetch(:moeda),
              oferta_ligada: booleano(gravado['oferta_ligada']).then { |valor| valor.nil? ? base.fetch(:oferta_ligada) : valor })
  end

  # -> { agente => Preco } de todos os agentes, na ordem de `PlanoDeAgente.agentes`.
  def todos
    Autonomia::PlanoDeAgente.agentes.index_with { |agente| de(agente) }
  end

  # -> o Preco do padrão do código, sem a configuração da instalação: o preço que as contas de antes do #3719 viram
  # na tela (a tarefa das contas atuais o grava).
  def padrao_de(agente)
    Preco.new(agente: agente.to_s, **padrao(agente.to_s))
  end

  # O padrão do código: o do Agente de Cotação e o da Prospecção aqui, o do contratado no catálogo.
  def padrao(agente)
    return PADRAO_DA_COTACAO if agente == AGENTE_DE_COTACAO
    return PADRAO_DA_PROSPECCAO if agente == PROSPECCAO

    modelo = Autonomia::Agents::Contratados::MODELOS.fetch(agente)
    { preco_mensal_centavos: modelo.fetch(:preco_mensal_centavos), dias_gratis: modelo.fetch(:dias_gratis),
      moeda: modelo.fetch(:moeda), oferta_ligada: true }
  end

  # -> o JSON da instalação como Hash de chaves texto; {} sem configuração ou sem como lê-la.
  def configurado
    ler(GlobalConfig.get_value(CONFIG))
  rescue *ERROS_DA_LEITURA => e
    Rails.logger.warn("[autonomia][precos_dos_agentes] configuração indisponível, valem os padrões #{e.class}")
    {}
  end

  # -> o valor da configuração (Hash, ou o JSON em texto que a página de código do super admin grava) como Hash de
  # chaves texto; {} quando vazio ou de outro tipo. JSON quebrado: JSON::ParserError.
  def ler(bruto)
    valor = bruto.is_a?(String) ? JSON.parse(bruto.presence || '{}') : bruto
    valor.is_a?(Hash) ? valor.deep_stringify_keys : {}
  end

  # Inteiro de verdade (número sem casa decimal, ou texto só com dígitos) entre 0 e `maximo`; senão nil.
  def inteiro(valor, maximo:)
    numero = case valor
             when Integer then valor
             when String then Integer(valor, 10, exception: false)
             end
    numero if numero&.between?(0, maximo)
  end

  def booleano(valor)
    valor if [true, false].include?(valor)
  end
end
