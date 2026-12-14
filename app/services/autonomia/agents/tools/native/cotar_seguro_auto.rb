# COTAR SEGURO AUTO (#3273, T12): a ferramenta do contratado "Seguro Auto Justos". Confere o pedido sem IO
# (`PedidoDoAuto`), cota (`SeguroAuto::Cotacao`: veículo, CPF, cotação, preços anuais), grava o plano ANUAL e baixa o PDF
# (`Gravacao`) e marca o PDF como cartão "antes da fala" (`EntregaDaCotacao`), as duas pela `RespostaDaCotacaoAuto`.
# A ferramenta não posta nada.
#
# ORDEM (plano T12): sem conversa recusa; o perfil primeiro (nota e passar, sem chamar a Justos, R-P24); sem placa nem
# chassi, o que falta recusa logo; o turno superado não cota; com placa e outro dado faltando, o carro vem junto do que
# falta (R-P25); o mesmo pedido de novo não cota de novo (R6, R-P23); o plano mantido sem cotar (`manter_plano`, R-C3).
# A `Falta` vira recusa pelo CÓDIGO LITERAL, uma chamada por motivo (`recusar_falta`; T10 correção 2); código fora do
# `case` é erro de programação e levanta.
#
# NUNCA LEVANTA com a Justos fora: o `Justos::Cliente::Erro` passa por `FalhasDoAuto`. Só o 4xx da cotação
# (`Cotacao::PedidoRecusado`) volta com a mensagem da Justos marcada como dado externo e sem nota (R-P26); o 4xx de
# qualquer outra chamada vira indisponível (`FalhasDoAuto.fora_da_cotacao`, T12 correção 1). O modelo recebe só o
# resumo (`ResumoDaCotacaoAuto`): nunca dado pessoal nem comissão (R4, R5). Só anual (C18).
class Autonomia::Agents::Tools::Native::CotarSeguroAuto < Autonomia::Agents::Tools::Native::Base
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  TURNO_SUPERADO = 'O cliente escreveu de novo e esta resposta não vai sair. Não cote agora.'.freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # ESCREVE: abre cotação na Justos, grava o plano anual nela, grava a cotação e manda o PDF ao cliente.
    def escreve? = true

    def slug
      'cotar_seguro_auto'
    end

    def tool_name
      'Cotar seguro auto'
    end

    def description
      'Cota o seguro auto ANUAL na Justos e devolve os planos com o preço anual, à vista e parcelado, e as coberturas; o ' \
        'PDF do plano gravado sai antes da sua resposta. Chame assim que tiver a placa (ou o chassi): a ferramenta diz o ' \
        'carro que achou e o que ainda falta (`faltando`). Mande só o que o cliente disse; o que ele não disse vai como ' \
        'null. Nunca invente preço nem cobertura.'
    end

    def args_registraveis
      %w[ja_tem_seguro versao_fipe zero_km fora_do_perfil plano manter_plano]
    end

    def params
      SeguroAuto::ParametrosDaCotacaoAuto::LISTA
    end
  end

  def call
    return error('cotacao_auto_sem_conversa') if conversa.nil?

    falta = falta_sem_chamada
    return recusar_falta(falta) if falta
    return recusar('turno_superado', TURNO_SUPERADO) if turno_superado?

    pedido_do_auto.faltando.any? ? carro_e_o_que_falta : cotar
  rescue SeguroAuto::Cotacao::PedidoRecusado => e
    falhou(e.erro)
  rescue Justos::Cliente::Erro => e
    falhou(SeguroAuto::FalhasDoAuto.fora_da_cotacao(e))
  end

  private

  # O que recusa sem nenhuma chamada: o perfil e, sem placa nem chassi, o que falta.
  def falta_sem_chamada
    perfil = pedido_do_auto.perfil
    return perfil if perfil

    pedido_do_auto.falta_dos_dados if pedido_do_auto.faltando.any? && !pedido_do_auto.veiculo?
  end

  # R-P25: o carro vem junto do pedido do que falta (ou a falta do próprio carro: versão, 0 km, perfil, não achado).
  def carro_e_o_que_falta
    dados = pedido_do_auto
    veiculo, falta = SeguroAuto::VeiculoDoAuto.resolver(cliente: cliente, placa: dados.placa, chassi: dados.chassi,
                                                        versao_fipe: dados.versao_fipe, zero_km: dados.zero_km, hoje: hoje)
    return recusar_falta(falta) if falta

    recusar_falta(pedido_do_auto.falta_dos_dados, veiculo: SeguroAuto::ResumoDaCotacaoAuto.veiculo(veiculo))
  end

  def cotar
    repetida = cotacao_do_mesmo_pedido
    return cotada(resposta.repetida(repetida)) if repetida

    mantido, falta = mantido_conferido
    return recusar_falta(falta) if falta

    cotacao, falta = SeguroAuto::Cotacao.new(cliente: cliente, pedido: pedido_do_auto, contexto: contexto).abrir(mantido)
    return recusar_falta(falta) if falta

    cotada(resposta.nova(cotacao))
  end

  # Saiu a cotação (nova ou a repetida): a lista da renovação pendente não vai mais ao contexto (#3289).
  def cotada(json)
    SeguroAuto::SeguradorasDaRenovacao.encerrar(conversa: conversa, agent: agent)
    json
  end

  def mantido_conferido
    return [nil, nil] if pedido_do_auto.manter_plano.nil?

    SeguroAuto::PlanoMantido.buscar(conversation_id: conversa.id, agent_id: agent.id, chave: pedido_do_auto.manter_plano)
  end

  # A cotação deste mesmo pedido nesta conversa, ainda na validade (R6).
  def cotacao_do_mesmo_pedido
    Autonomia::Agents::CotacaoDeAuto.where(conversation_id: conversa.id, autonomia_agent_id: agent.id, chave_do_pedido: chave)
                                    .where('expira_em > ?', Time.current).order(:id).last
  end

  def falhou(erro)
    SeguroAuto::FalhasDoAuto.tratar(erro, acao: self.class.slug, agent: agent, conversation: conversa)
  end

  # Uma chamada LITERAL por código de `Falta` (T10 correção 2). `veiculo`: o carro achado, junto do que falta (R-P25).
  def recusar_falta(falta, veiculo: nil)
    texto = texto_da_falta(falta, veiculo)
    case falta.codigo
    when 'versao_fipe' then recusar('versao_fipe', texto, faltando: falta.faltando)
    when 'zero_km' then recusar('zero_km', texto, faltando: falta.faltando)
    when 'veiculo_nao_encontrado' then recusar('veiculo_nao_encontrado', texto, faltando: falta.faltando)
    when 'veiculo_sem_fipe' then recusar('veiculo_sem_fipe', texto, faltando: falta.faltando)
    when 'fora_do_perfil' then recusar('fora_do_perfil', com_nota_do_perfil(falta, texto), faltando: falta.faltando)
    else recusar_falta_do_pedido(falta, texto)
    end
  end

  def recusar_falta_do_pedido(falta, texto)
    case falta.codigo
    when 'dados_da_cotacao_auto' then recusar('dados_da_cotacao_auto', texto, faltando: falta.faltando)
    when 'dados_do_segurado' then recusar('dados_do_segurado', texto, faltando: falta.faltando)
    when 'seguradora_anterior' then recusar('seguradora_anterior', texto, faltando: falta.faltando)
    when 'plano_auto_inexistente' then recusar('plano_auto_inexistente', texto, faltando: falta.faltando)
    else raise ArgumentError, "código de Falta sem recusa em cotar_seguro_auto: #{falta.codigo}"
    end
  end

  # O texto ao modelo: o que fazer, os nomes do que falta e o que mais ele precisa (lista de versões, de seguradoras, de
  # planos; o carro achado). Nunca dado pessoal: a `Falta` não carrega nenhum.
  def texto_da_falta(falta, veiculo)
    corpo = { instrucao: falta.texto, faltando: falta.faltando }.merge(falta.extra.except('motivo').symbolize_keys)
    JSON.generate(veiculo ? corpo.merge(veiculo: veiculo) : corpo)
  end

  # Todo `fora_do_perfil` (o que o cliente contou, FIPE acima do teto, carro velho demais) deixa a nota à equipe, uma
  # por conversa (contrato T12 do ledger, T16 correção 3).
  def com_nota_do_perfil(falta, texto)
    SeguroAuto::FalhasDoAuto.nota_fora_do_perfil(conversation: conversa, motivo: falta.extra.fetch('motivo'))
    texto
  end

  # Cópia de `CotarSeguroViagem#turno_superado?` (plano T12, passo 3): o turno que já não vai postar não cota.
  def turno_superado?
    mensagem = delivery.origin_message_id
    return false if mensagem.blank?

    delivery.leitura&.ler_agora
    ::Autonomia::Agents::Operate::ReplyJob.turno_superado?(Conversation.find(conversa.id), mensagem, agent,
                                                           lidas: delivery.lidas_no_turno)
  end

  # A gravação do plano, o cartão do PDF e o resumo ao modelo (R-P23 na repetição).
  def resposta
    @resposta ||= SeguroAuto::RespostaDaCotacaoAuto.new(cliente: cliente, pedido: pedido_do_auto, delivery: delivery, conversa: conversa)
  end

  # Nunca `pedido`: esse é o público do `Native::Base` (a identidade do pedido que o `Bound` compara; T12 correção 2).
  def pedido_do_auto
    @pedido_do_auto ||= SeguroAuto::PedidoDoAuto.new(params)
  end

  def chave
    @chave ||= SeguroAuto::Chaves.do_pedido(conversation_id: conversa.id, corpo_canonico: pedido_do_auto.canonico)
  end

  def contexto
    { conversa: conversa, agent: agent, chave_do_pedido: chave, hoje: hoje, fuso: fuso }
  end

  def conversa
    delivery.try(:conversation)
  end

  # O fuso da conta e o dia de hoje nele: perto da meia-noite, o do servidor já seria amanhã.
  def fuso
    @fuso ||= Crm::Timezone::Resolver.new(account: account).zone_or_default
  end

  def hoje
    @hoje ||= fuso.today
  end

  # R-P13: o cliente do acesso gravado do agente, com a conta para guardar o Bearer.
  def cliente
    @cliente ||= Justos::Cliente.do_acesso(agent.acesso_da_seguradora)
  end
end
