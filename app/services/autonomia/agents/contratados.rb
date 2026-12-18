# CATÁLOGO DOS AGENTES CONTRATADOS (#3211): modelos de agente que a Autonom.ia mantém e a conta apenas contrata
# (nome do agente, nome e apresentação da corretora). Cada modelo é uma entrada de `MODELOS`; o agente guarda a marca
# em `config['contratado']` e a instrução é montada a cada turno por `Contratados::Instrucao`, do arquivo da pasta do
# modelo, para o deploy seguinte valer sem tocar nos agentes já criados.
module Autonomia::Agents::Contratados
  MARCA = 'contratado'.freeze
  # A chave do `config` com a versão da base semeada (gravada ao contratar; reservada na API).
  BASE_VERSAO = 'contratado_base_versao'.freeze

  # O que a conversa do WhatsApp pede do PR 1 (espera a fala, fila, entrega inteira, ritmo do canal). Este PR só
  # GRAVA as quatro chaves no `config` do agente; quem as lê é o PR 1, então nada daqui chama código dele.
  CONVERSA_DO_PR1 = {
    'conversa_espera_a_fala' => true,
    'conversa_em_fila' => true,
    'conversa_entrega_inteira' => true,
    'conversa_ritmo_do_canal' => true
  }.freeze

  # Chaves de cada entrada que pedem explicação (#3273); o `contratados_spec` confere as obrigatórias em toda entrada:
  # - `referencia_da_base` (obrigatória): a `reference` da fonte de sistema da base oficial do modelo
  #   (`Contratados::Base`), que também exige a pasta `base/` do modelo. Ausente quebra a semeadura.
  # - `prontas` (obrigatória): as ferramentas prontas que o modelo usa; `[]` = o modelo não usa prontas e não exige as
  #   flags delas para ser liberado (`prontas_ligadas?`). Ausente quebra a liberação e o `Contratar`, de propósito.
  # - `seguradora` (obrigatória): o fornecedor do modelo, uma das chaves de `Seguradoras::Fornecedores`.
  # - `rele_anexos` (opcional; ausente = false): o agente relê os anexos anteriores da conversa; lido por
  #   `Operate::Responder#media`, que chama `Contratados::AnexosAnteriores`.
  # - `rodadas` (opcional; ausente = as rodadas de sempre): quantas idas ao modelo o turno do contratado pode fazer, com
  #   uma escrita por turno (`Contratados.rodadas`, lido por `RodadasDoTurno`).
  # - `sites_da_busca` (opcional; ausente = a busca na web sem limite): os únicos domínios em que a busca na web do
  #   agente procura (`Contratados.sites_da_busca`, lido pelo `Answerer`). Fonte oficial do fornecedor e do regulador.
  # - `contexto_da_cotacao` (opcional; ausente = nada): o nome do módulo que devolve, em todo turno, a cotação em
  #   andamento na conversa como dado do sistema (`texto(conversation:, agent:)`, nil sem cotação), porque o retorno das
  #   ferramentas não volta ao modelo no turno seguinte (#3281). Lido por `Operate::Responder#contexto_do_turno_com_passagem`
  #   e, na ligação, por `Voz::Instrucao.memoria` (#3759). Com `abertura(conversation:, agent:)`, também a frase com que a
  #   ligação retoma a cotação (`Voz::Retomada`).
  # - `voz` (opcional; ausente = o contratado não atende ligação): `{ instrucao: 'voz.md' }`, o texto da pasta do modelo
  #   que a voz recebe no lugar da instrução do WhatsApp, que não cabe na ligação (#3642). Lido por
  #   `Contratados::Instrucao.da_voz`; o backend da ligação continua com a instrução inteira (`Voz::Instrucao.do_apoio`).
  # - `usar_quando` (opcional; ausente = a frase de `Contratar::USAR_QUANDO`): quando o agente usa cada pronta, por fonte.
  MODELOS = {
    'seguro_viagem_universal' => {
      flag: 'agente_seguro_viagem_universal',
      agent_type: 'sdr',
      pasta: Pathname.new(__dir__).join('contratados', 'seguro_viagem_universal'),
      arquivo: 'instrucao.md',
      voz: { instrucao: 'voz.md' }.freeze,
      # A `reference` da fonte de sistema da base oficial (`Contratados::Base`).
      referencia_da_base: 'Base oficial Universal',
      ferramentas_nativas: %w[cotar_seguro_viagem detalhes_da_cotacao gerar_proposta_seguro_viagem situacao_do_pagamento
                              segunda_via_do_voucher coberturas_dos_planos],
      prontas: %w[cep cpf],
      seguradora: 'universal',
      # #3759: a cotação em andamento volta em todo turno, no texto e na voz, e a ligação começa retomando por ela.
      contexto_da_cotacao: 'Autonomia::Agents::Tools::Native::SeguroViagem::CotacaoNoTurno',
      # Para quem o modelo existe (#3269): a conta do nicho seguros com perfil corretora. Cada modelo diz o seu.
      segmento: { nicho: Autonomia::Agents::Nicho::SEGUROS, perfil: 'corretora' }.freeze,
      conversa: CONVERSA_DO_PR1.merge('humanize_delivery' => true, 'voice_reply' => true),
      # O preço (#3270): os dias grátis contam da primeira contratação do modelo na conta (`Contratados::Gratis`); depois,
      # o valor mensal vai na fatura da Hub2You. #3719: aqui fica só o PADRÃO. Quem lê o preço de hoje lê
      # `Autonomia::PrecosDosAgentes` (a instalação pode mudar), e a conta que contratou tem o dela gravado no plano.
      dias_gratis: 7,
      preco_mensal_centavos: 19_700,
      moeda: 'BRL'
    }.freeze,
    # Seguro Auto Justos (#3273): seguro auto ANUAL pela Justos. Não usa as prontas (CPF e placa vêm da própria Justos)
    # e o turno tem 3 rodadas com uma escrita, para cotar e gravar o plano na mesma resposta.
    'seguro_auto_justos' => {
      flag: 'agente_seguro_auto_justos',
      agent_type: 'sdr',
      pasta: Pathname.new(__dir__).join('contratados', 'seguro_auto_justos'),
      arquivo: 'instrucao.md',
      voz: { instrucao: 'voz.md' }.freeze,
      referencia_da_base: 'Base oficial Justos',
      ferramentas_nativas: %w[cotar_seguro_auto simular_seguro_auto escolher_plano_seguro_auto gerar_proposta_seguro_auto],
      prontas: [],
      seguradora: 'justos',
      rele_anexos: true,
      rodadas: 3,
      # #3279: a busca sem limite trazia artigo do Portal do Corretor e matéria de imprensa para o cliente.
      sites_da_busca: %w[justos.com.br susep.gov.br].freeze,
      contexto_da_cotacao: 'Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno',
      segmento: { nicho: Autonomia::Agents::Nicho::SEGUROS, perfil: 'corretora' }.freeze,
      conversa: CONVERSA_DO_PR1.merge('humanize_delivery' => true, 'voice_reply' => true),
      dias_gratis: 7,
      preco_mensal_centavos: 19_700,
      moeda: 'BRL'
    }.freeze,
    # Seguro Garantia Akad (#3967): licitação, contrato e recurso trabalhista, do pedido à apólice e ao boleto. Relê o edital
    # mandado em turnos anteriores, e o turno tem 3 rodadas para conferir a empresa e cotar na mesma resposta.
    'seguro_garantia_akad' => {
      flag: 'agente_seguro_garantia_akad',
      agent_type: 'sdr',
      pasta: Pathname.new(__dir__).join('contratados', 'seguro_garantia_akad'),
      arquivo: 'instrucao.md',
      voz: { instrucao: 'voz.md' }.freeze,
      referencia_da_base: 'Base oficial Akad',
      ferramentas_nativas: %w[ler_edital_garantia conferir_empresa_garantia cotar_seguro_garantia emitir_seguro_garantia montar_caso_garantia],
      prontas: %w[cnpj cpf cep feriados compras_governo],
      usar_quando: {
        'cnpj' => 'para saber o nome da empresa ou do órgão de um CNPJ que o cliente falou ou digitou',
        'cpf' => 'no recurso trabalhista, para conferir o CPF de quem moveu a ação',
        'cep' => 'no recurso trabalhista, para conferir o CEP de quem moveu a ação',
        'feriados' => 'para contar os dias úteis até a data em que a garantia precisa ser entregue',
        'compras_governo' => 'quando o cliente não tem o edital nem o link, para achar a licitação pela cidade e pelo assunto'
      }.freeze,
      seguradora: 'akad',
      rele_anexos: true,
      rodadas: 3,
      sites_da_busca: %w[akadseguros.com.br susep.gov.br pncp.gov.br].freeze,
      contexto_da_cotacao: 'Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoNoTurno',
      segmento: { nicho: Autonomia::Agents::Nicho::SEGUROS, perfil: 'corretora' }.freeze,
      conversa: CONVERSA_DO_PR1.merge('humanize_delivery' => true, 'voice_reply' => true),
      dias_gratis: 7,
      preco_mensal_centavos: 19_700,
      moeda: 'BRL'
    }.freeze
  }.freeze

  # Marca presente e incompleta: o erro leva só o NOME do campo (nunca o valor), como o da Lia.
  class DadosIncompletos < Autonomia::Insurance::QuoteAgent::Builder::EscolhasIncompletas; end

  module_function

  def marca(agent)
    marca = agent&.config.to_h[MARCA]
    marca.is_a?(Hash) ? marca : nil
  end

  # -> o modelo do catálogo, ou nil (quem não é contratado, ou marca com modelo que o catálogo não tem).
  def modelo(agent)
    MODELOS[marca(agent)&.dig('modelo')]
  end

  # O catálogo da tela lista o modelo LIBERADO, mesmo sem a chave de IA da conta: quem clica em "Contratar" recebe a
  # recusa `sem_chave_de_ia`, que diz o que falta e onde resolver, em vez de um cartão que some sem explicação.
  def disponiveis(account)
    MODELOS.keys.select { |chave| liberado?(account, chave) }
  end

  # O segmento da conta (nicho E perfil) é o que o modelo pede? Conta sem escolha vale o padrão da instalação, que
  # `Nicho.for` já devolve (o mesmo critério de `Carteira::Acesso.liberada?`, que compara só o nicho).
  def segmento_certo?(account, modelo)
    escolha = Autonomia::Agents::Nicho.for(account)
    escolha.nicho == modelo[:segmento][:nicho] && escolha.perfil == modelo[:segmento][:perfil]
  end

  # O segmento do modelo, a flag, as das prontas (se o modelo usa prontas) e o cofre: o modelo existe para a conta.
  def liberado?(account, chave)
    modelo = MODELOS[chave]
    return false if modelo.nil? || account.nil?

    segmento_certo?(account, modelo) &&
      account.feature_enabled?(modelo[:flag]) &&
      prontas_ligadas?(account, modelo) &&
      Chatwoot.encryption_configured?
  end

  # As flags das prontas só contam para o modelo que usa prontas (`modelo[:prontas]`; #3273): a das prontas e a da fase de
  # cada fonte que ele usa (#3967: a compra do governo é de outra fase). Sem uma delas, o "Contratar" recusaria no fim, então
  # o modelo nem é oferecido.
  def prontas_ligadas?(account, modelo)
    modelo.fetch(:prontas).all? do |fonte|
      Autonomia::FerramentasProntas.disponivel?(account, Autonomia::FerramentasProntas::Catalogo.buscar(fonte))
    end
  end

  # Liberado E com a chave de IA da PRÓPRIA conta (`Base.chave_da_conta`). O contratado conversa, busca na base e fala
  # por áudio com a chave da conta; a da instalação nunca paga o atendimento de um cliente (regra do Rodrigo, #3204).
  def disponivel?(account, chave)
    liberado?(account, chave) && Autonomia::Agents::Contratados::Base.chave_da_conta(account).present?
  end

  # As rodadas do turno do contratado cujo modelo as diz (`rodadas`), com uma escrita por turno
  # (`Tools::UmaEscritaPorTurno`) e o prazo das prontas. -> kwargs para o `Answerer`, ou nil (vale a regra de sempre).
  def rodadas(agent)
    rodadas = modelo(agent)&.dig(:rodadas)
    return nil if rodadas.nil?

    { max_rodadas: rodadas, max_segundos: Autonomia::FerramentasProntas::PRAZO_DAS_RODADAS, uma_escrita_por_turno: true }
  end

  # -> os domínios a que a busca na web do contratado se limita, ou nil (sem limite, ou quem não é contratado).
  def sites_da_busca(agent)
    modelo(agent)&.dig(:sites_da_busca)
  end

  # -> a cotação em andamento na conversa, como texto do contexto do turno, ou nil (sem cotação, modelo sem a chave, ou
  # quem não é contratado). #3281.
  def contexto_da_cotacao(agent, conversation)
    modulo = modelo(agent)&.dig(:contexto_da_cotacao)
    modulo&.constantize&.texto(conversation: conversation, agent: agent)
  end

  # -> a frase com que a ligação retoma a cotação em andamento (#3759), ou nil: sem cotação, ou o módulo do modelo não
  # monta a frase (o auto, por enquanto).
  def abertura_da_voz(agent, conversation)
    modulo = modelo(agent)&.dig(:contexto_da_cotacao)&.constantize
    modulo.abertura(conversation: conversation, agent: agent) if modulo.respond_to?(:abertura)
  end

  # -> os slugs das ferramentas nativas do modelo; nil para quem não é contratado.
  def ferramentas(agent)
    modelo(agent)&.fetch(:ferramentas_nativas)
  end
end
