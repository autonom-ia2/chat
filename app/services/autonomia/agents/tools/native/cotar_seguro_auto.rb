# COTAR SEGURO AUTO (#3273, T12): a ferramenta do contratado "Seguro Auto Justos". Confere o pedido sem IO
# (`PedidoDoAuto`), cota (`SeguroAuto::Cotacao`: veículo, CPF, cotação, preços anuais), grava o plano ANUAL e baixa o PDF
# (`Gravacao`) e marca o PDF como cartão "antes da fala" (`EntregaDaCotacao`). A ferramenta não posta nada.
#
# ORDEM (plano T12): sem conversa recusa; o perfil primeiro (nota e passar, sem chamar a Justos, R-P24); sem placa nem
# chassi, o que falta recusa logo; o turno superado não cota; com placa e outro dado faltando, o carro vem junto do que
# falta (R-P25); o mesmo pedido de novo não cota de novo (R6, R-P23); o plano mantido sem cotar (`manter_plano`, R-C3).
# A `Falta` vira recusa pelo CÓDIGO LITERAL, uma chamada por motivo (`recusar_falta`; T10 correção 2); código fora do
# `case` é erro de programação e levanta.
#
# NUNCA LEVANTA com a Justos fora: o `Justos::Cliente::Erro` passa por `FalhasDoAuto` (o 4xx da cotação volta com a
# mensagem da Justos marcada como dado externo e sem nota, R-P26). O modelo recebe só o resumo (`ResumoDaCotacaoAuto`):
# nunca dado pessoal nem comissão (R4, R5). Só anual (C18).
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
      %w[ja_tem_seguro versao_fipe zero_km fora_do_perfil manter_plano]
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

    pedido.faltando.any? ? carro_e_o_que_falta : cotar
  rescue Justos::Cliente::Erro => e
    SeguroAuto::FalhasDoAuto.tratar(e, acao: self.class.slug, agent: agent, conversation: conversa)
  end

  private

  # O que recusa sem nenhuma chamada: o perfil e, sem placa nem chassi, o que falta.
  def falta_sem_chamada
    perfil = pedido.perfil
    return perfil if perfil

    pedido.falta_dos_dados if pedido.faltando.any? && !pedido.veiculo?
  end

  # R-P25: o carro vem junto do pedido do que falta (ou a falta do próprio carro: versão, 0 km, perfil, não achado).
  def carro_e_o_que_falta
    veiculo, falta = SeguroAuto::VeiculoDoAuto.resolver(cliente: cliente, placa: pedido.placa, chassi: pedido.chassi,
                                                        versao_fipe: pedido.versao_fipe, zero_km: pedido.zero_km, hoje: hoje)
    return recusar_falta(falta) if falta

    recusar_falta(pedido.falta_dos_dados, veiculo: SeguroAuto::ResumoDaCotacaoAuto.veiculo(veiculo))
  end

  def cotar
    repetida = cotacao_do_mesmo_pedido
    return repetir(repetida) if repetida

    mantido, falta = mantido_conferido
    return recusar_falta(falta) if falta

    cotacao, falta = SeguroAuto::Cotacao.new(cliente: cliente, pedido: pedido, contexto: contexto).abrir(mantido)
    return recusar_falta(falta) if falta

    gravar_e_responder(cotacao)
  end

  def mantido_conferido
    return [nil, nil] if pedido.manter_plano.nil?

    SeguroAuto::PlanoMantido.buscar(conversation_id: conversa.id, agent_id: agent.id, chave: pedido.manter_plano)
  end

  # A cotação deste mesmo pedido nesta conversa, ainda na validade (R6).
  def cotacao_do_mesmo_pedido
    Autonomia::Agents::CotacaoDeAuto.where(conversation_id: conversa.id, autonomia_agent_id: agent.id, chave_do_pedido: chave)
                                    .where('expira_em > ?', Time.current).order(:id).last
  end

  # R-P23 (T11 correções 2 e 3, requisitos do T11 aprovado). Plano gravado com chave e sem `incerto`: o PDF já saiu →
  # o resumo guardado, sem gravar nem marcar; o PDF guardado ainda vale e não saiu → marca o cartão de novo; o PDF não
  # existe mais (varrido, ou nunca baixado) → grava de novo com PDF. Sem plano gravado (o PUT falhou) ou com a gravação
  # incerta (conflito): só a gravação, sem cotar de novo. Cotação que já tem proposta (ou o marcador do convert) nunca
  # recebe outro PUT: o efeito na Justos de regravar uma cotação convertida é desconhecido (contrato T13 do ledger).
  def repetir(cotacao)
    gravado = cotacao.gravado.to_h
    firme = gravado['chave'].present? && gravado['incerto'].blank?
    return responder(cotacao, pdf_vai_junto: false, ja_enviado: true) if firme && SeguroAuto::EntregaDaCotacao.saiu?(cotacao)
    return responder(cotacao, pdf_vai_junto: false) if cotacao.proposta.present?
    return gravar_e_responder(cotacao) unless firme

    cartao = SeguroAuto::EntregaDaCotacao.cartao(cotacao)
    return gravar_e_responder(cotacao, gravado['chave']) if SeguroAuto::EntregaDaCotacao.motivo_para_nao_postar(cartao, conversa)

    delivery.trocar_cartao(cartao)
    responder(cotacao, pdf_vai_junto: true)
  end

  # O PUT anual do plano e o PDF dele, fora de transação (R-P20); com o PDF, o cartão "antes da fala" da cópia gravada.
  def gravar_e_responder(cotacao, chave_do_plano = SeguroAuto::Cotacao.chave_inicial(cotacao, pedido.manter_plano))
    resultado = SeguroAuto::Gravacao.gravar!(cliente: cliente, cotacao: cotacao, chave_do_plano: chave_do_plano, com_pdf: true)
    gravada = resultado[:cotacao]
    delivery.trocar_cartao(SeguroAuto::EntregaDaCotacao.cartao(gravada)) if resultado[:pdf]
    responder(gravada, pdf_vai_junto: resultado[:pdf])
  end

  def responder(cotacao, pdf_vai_junto:, ja_enviado: false)
    SeguroAuto::ResumoDaCotacaoAuto.json(cotacao, pdf_vai_junto: pdf_vai_junto, ja_enviado: ja_enviado,
                                                  aviso_renovacao: pedido.sem_apolice?)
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

  def pedido
    @pedido ||= SeguroAuto::PedidoDoAuto.new(params)
  end

  def chave
    @chave ||= SeguroAuto::Chaves.do_pedido(conversation_id: conversa.id, corpo_canonico: pedido.canonico)
  end

  def contexto
    { conversa: conversa, agent: agent, chave_do_pedido: chave, hoje: hoje }
  end

  def conversa
    delivery.try(:conversation)
  end

  # O dia de hoje no fuso da conta: perto da meia-noite, o do servidor já seria amanhã.
  def hoje
    @hoje ||= Crm::Timezone::Resolver.new(account: account).zone_or_default.today
  end

  # R-P13: o cliente do acesso gravado do agente, com a conta para guardar o Bearer.
  def cliente
    @cliente ||= Justos::Cliente.do_acesso(agent.acesso_da_seguradora)
  end
end
