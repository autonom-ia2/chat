# A OPÇÃO "Responder sobre o seguro do cliente" (#4066; decisão do Rodrigo, 23/12/2026): a corretora liga em cada agente, ao
# criar ou na página dele. Nenhum agente nasce com ela, e nenhum existente a ganhou: sem a chave no `config`, desligada. A
# flag da conta (Tools::Native::SegurosDoCliente.ligada?) só faz a opção aparecer.
#
# - `ligada?`: o que a consulta (SegurosDoCliente.com_seguros) exige;
# - `em_uso?`: algum agente que está atendendo tem a opção. Sem nenhum, a rotina não lê os PDFs da conta (Carteira::Coberturas.liberada?): a
#   leitura é paga e ninguém usaria. O de quem tem o link de "Meus seguros" é lido (`pode_ler?`);
# - `para`: o que a página do agente e a Confira mostram, com o passo que falta para funcionar.
module Autonomia::Agents::OpcaoDoSeguro
  CHAVE = 'responde_sobre_o_seguro'.freeze

  # Com a opção ligada, quem responde sobre o seguro é o agente (#4204). A instrução dele foi escrita sem a consulta, pelo dono ou pelo
  # nosso Construtor ("nunca diga que está coberto", "todo sinistro vai para a equipe"), e ele obedecia mesmo com a resposta na mão. Vai
  # depois dela, no texto (PromptBuilder) e na ligação (Voz::SeguroNaLigacao), e ninguém precisa editar o agente.
  REGRA = <<~REGRA.strip.freeze
    # O seguro do cliente
    Você abre a apólice do cliente (`seguros_do_cliente`) e responde sobre ela: se cobre, franquia, limite, assistência, parcela e vigência. Está coberto: diga que cobre, a franquia e o telefone para acionar, e pare aí.
    No seguro dele, isto vale sobre o que foi dito acima: responda você, pela consulta, sem confirmar antes nem passar a pergunta para a equipe.
  REGRA

  # As linhas do texto do ramo (config/agentes_por_pacote/seguros/*/agentes.md) que mandam o contrário. O agente guarda o texto com
  # que nasceu, então elas saem na hora de montar o pedido (`sem_travas`), e só com a consulta no turno.
  TRAVAS_DO_RAMO = [
    '- Preço, cobertura, aceitação e prazo de emissão são da seguradora. Só confirme o que estiver na apólice ou no que a equipe da corretora ' \
    'informou.',
    '- Quando não souber a resposta ou o caso for da equipe, passe para uma pessoa da equipe em vez de responder.',
    '- Preço, cobertura e prazo vêm da oferta do produto e do que a equipe informou. Não invente nem prometa.',
    '- Rede, cobertura, carência, autorização, preço e reajuste são da operadora: só confirme o que veio dela ou da equipe.',
    '- Quando não souber ou o caso for da equipe, passe para uma pessoa da equipe.',
    '- Aceitação, cobertura e valor de indenização saem da análise da seguradora. Não antecipe resultado.'
  ].freeze

  module_function

  def ligada?(agent)
    ActiveModel::Type::Boolean.new.cast(agent.config.to_h[CHAVE]) == true
  end

  def sem_travas(texto) = texto.to_s.lines.reject { |linha| TRAVAS_DO_RAMO.include?(linha.strip) }.join.strip

  def em_uso?(account)
    ::Autonomia::Agents::Agent.kept.active.where(account_id: account.id, enabled: true).where('config ->> ? = ?', CHAVE, 'true')
                              .any? { |agent| cabe?(agent) }
  end

  # O agente que pode ter a opção: o da própria conta, que fala com o cliente numa conversa.
  def cabe?(agent)
    !agent.actuation_internal? && !agent.contratado? && !agent.so_comentarios? && agent.agent_type != 'insurance_quote' &&
      agent.config.to_h['system_key'].blank?
  end

  # nil sem a flag: nada mais é lido. `canais`: aqueles em que a consulta funciona (Carteira::NumeroDaConversa), com o tipo de cada um
  # (`canal`, como em CanaisOcupadosFinder; o de API aqui é sempre o WhatsApp por QR Code).
  def da_conta(account)
    return unless ::Autonomia::Agents::Tools::Native::SegurosDoCliente.ligada?(account)

    { 'tem_seguros' => ::Carteira::ClienteDoNumero.alguem_na_carteira?(account),
      'canais' => canais(account).order(:name, :id).pluck(:id, :name, :channel_type).map do |id, nome, tipo|
        { 'id' => id, 'nome' => nome, 'canal' => ::Autonomia::CanaisOcupadosFinder::CANAL_DO_TIPO.fetch(tipo, 'whatsapp') }
      end }
  end

  # `conta`: o de `da_conta`, lido uma vez por resposta. `atende_em`: os canais de `canais` em que este agente atende. Sobre os
  # vínculos já carregados: a lista não faz consulta por agente.
  def para(agent, conta: da_conta(agent.account))
    return if conta.nil? || !cabe?(agent)

    caixas = agent.agent_inboxes.select { |vinculo| vinculo.deleted_at.nil? }.map(&:inbox_id)
    atende_em = conta['canais'].select { |canal| caixas.include?(canal['id']) }
    # `oficiais` e `atende_no`: a aba do painel aberta antes do #4147 ainda os lê. Saem numa próxima entrega.
    conta.merge('ligado' => ligada?(agent), 'atende_em' => atende_em, 'oficiais' => conta['canais'], 'atende_no' => atende_em.first)
  end

  def canais(account)
    caixas = account.inboxes
    caixas.where(channel: oficiais(account)).or(caixas.where(channel: por_qr_code(account)))
          .or(caixas.where(channel_type: ::Carteira::PessoaDoCanal::CANAIS))
  end

  def oficiais(account)
    ::Channel::Whatsapp.where(account_id: account.id, provider: ::Autonomia::Agents::Operate::RitmoDoCanal::PROVEDOR_OFICIAL)
  end

  def por_qr_code(account)
    ::Channel::Api.where(account_id: account.id).where("additional_attributes ->> 'provider' = ?", 'waha')
  end
  private_class_method :canais, :oficiais, :por_qr_code
end
