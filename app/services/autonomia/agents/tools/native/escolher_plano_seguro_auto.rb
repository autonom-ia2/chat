# ESCOLHER PLANO SEGURO AUTO (#3273, T13): o cliente quer outro plano da última cotação de auto (um pronto, o
# personalizado ou uma simulação `ajuste_N`). Grava o plano ANUAL na Justos e baixa o PDF dele, sem cotação nova
# (exemplo 11 do HTML, aceite 9: "ao escolher outra opção recebe o PDF dela"); o PDF sai como cartão antes da fala. É
# também o passo antes do resumo quando o plano a fechar não é o do último PDF (R-C4). A ferramenta não posta nada.
#
# ORDEM: sem cotação deste agente na conversa recusa; proposta sendo gerada agora para este carro (reserva ou convert
# em curso, T14 correção 1) recusa `proposta_auto_em_andamento`; incerta, `proposta_auto_incerta` com a nota da incerta
# (correção 3); proposta já feita nesta cotação ou noutra deste agente
# na conversa do mesmo carro (`PropostaNoMesmoCarro`, contrato T13 do ledger) recusa `proposta_ja_gerada` com a nota à
# equipe, sem PUT nem PDF (a Justos não cancela proposta pela API; vem antes da validade, como no T14); cotação vencida recusa;
# plano que a cotação não tem recusa com as chaves (`LeituraDaCotacaoAuto`). Depois a `EntregaDoPlanoAuto`, a mesma
# peça da cotação: o mesmo plano já gravado e com o PDF entregue não grava de novo (`ja_enviado`); com o PDF guardado que
# ainda vale (marcado neste turno, ou não saiu), só remarca o cartão; senão grava com PDF (R-P23, T11 correção 3).
#
# NUNCA LEVANTA com a Justos fora: o `Justos::Cliente::Erro` passa por `FalhasDoAuto` (o 4xx do PUT ou do PDF é
# indisponível, `fora_da_cotacao`). O PDF que falhou não para a escolha: o plano fica gravado e `pdf_vai_junto` falso.
# O modelo recebe só o resumo do plano: nunca dado pessoal nem comissão (R4, R5). Só anual (C18).
class Autonomia::Agents::Tools::Native::EscolherPlanoSeguroAuto < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto

  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  TEXTO_PROPOSTA = 'A proposta deste carro já foi gerada, e a Justos não cancela proposta pela API: o plano NÃO foi ' \
                   'trocado. Não chame de novo. Diga ao cliente em uma frase que a equipe vai ver a troca com ele e passe ' \
                   'a conversa para a equipe. A nota para a equipe já foi deixada.'.freeze
  TEXTO_EM_CURSO = 'A proposta deste carro está sendo gerada agora: o plano NÃO foi trocado. Não chame de novo nesta ' \
                   'resposta. Diga ao cliente em uma frase que a proposta está saindo e, se ele ainda quiser outro plano, ' \
                   'que a equipe vai ver com ele.'.freeze
  # T14 correção 3: a proposta deste carro pode ter saído (convert sem resposta certa, ou parado no meio).
  TEXTO_INCERTA = 'A proposta deste carro pode ter saído na Justos, e a equipe confere no portal: o plano NÃO foi trocado. ' \
                  'Não chame de novo. Diga ao cliente em uma frase que a equipe vai conferir a proposta e passe a conversa ' \
                  'para a equipe.'.freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # ESCREVE: grava o plano anual na Justos e manda o PDF dele ao cliente.
    def escreve? = true

    def slug
      'escolher_plano_seguro_auto'
    end

    def tool_name
      'Escolher plano do seguro auto'
    end

    def description
      'Grava na Justos o plano ANUAL que o cliente escolheu na última cotação de auto (um pronto, o personalizado ou uma ' \
        'simulação ajuste_N) e manda o PDF dele, que sai antes da sua resposta; devolve o preço anual, à vista e ' \
        'parcelado. Chame quando o cliente quer outro plano, e antes do resumo da proposta quando o plano a fechar não é o ' \
        'do último PDF. Não cota de novo.'
    end

    def args_registraveis
      %w[plano]
    end

    def params
      [{ 'name' => 'plano', 'type' => 'string', 'required' => true,
         'description' => 'A chave do plano escolhido, como veio em `planos` (completo, terceiros, roubo_e_furto, ' \
                          'personalizado ou ajuste_N).' }]
    end
  end

  def call
    cotacao = ultima_cotacao_auto
    return recusa_sem_cotacao_auto if cotacao.nil?

    da_proposta = recusa_da_proposta(cotacao)
    return da_proposta if da_proposta
    return recusa_da_cotacao_vencida if cotacao.vencida?
    return recusa_do_plano_inexistente(cotacao, 'plano') if cotacao.plano(chave).nil?

    responder(entrega.entregar(cotacao, chave))
  rescue Justos::Cliente::Erro => e
    falhou(e)
  rescue SeguroAuto::ReservaDaGravacao::Impedida => e
    recusa_pela(e.com_proposta)
  end

  private

  # A proposta deste carro, em curso ou feita, impede o PUT. -> o texto da recusa, ou nil. A mesma conferência roda de
  # novo sob a trava, antes do PUT (`ReservaDaGravacao`, T14 correção 2): a proposta reservada depois desta leitura cai
  # no `Impedida` e recusa igual.
  def recusa_da_proposta(cotacao)
    com_proposta = SeguroAuto::PropostaNoMesmoCarro.da(cotacao)
    recusa_pela(com_proposta) if com_proposta
  end

  def recusa_pela(com_proposta)
    case SeguroAuto::PropostaNoMesmoCarro.situacao(com_proposta.proposta)
    when :em_curso then proposta_em_curso
    when :incerta then proposta_incerta(com_proposta)
    else proposta_ja_gerada(com_proposta)
    end
  end

  # A mesma nota da proposta incerta do `gerar_proposta_seguro_auto` (a chave leva o slug dele e a cotação): uma só.
  def proposta_incerta(com_proposta)
    SeguroAuto::FalhasDoAuto.avisar_proposta_incerta(acao: Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto.slug,
                                                     conversation: conversa, cotacao_id: com_proposta.id)
    recusar('proposta_auto_incerta', TEXTO_INCERTA)
  end

  # A proposta deste carro está sendo gerada agora (reserva ou convert de outra chamada, T14 correção 1): nenhum PUT.
  def proposta_em_curso
    recusar('proposta_auto_em_andamento', TEXTO_EM_CURSO)
  end

  def proposta_ja_gerada(com_proposta)
    SeguroAuto::PropostaNoMesmoCarro.avisar_equipe(conversation: conversa, com_proposta: com_proposta)
    recusar('proposta_ja_gerada', TEXTO_PROPOSTA)
  end

  # Sempre a cópia que vale depois da entrega (a gravada, quando houve PUT).
  def responder(entregue)
    extra = { 'pdf_vai_junto' => entregue.pdf_vai_junto }
    extra['ja_enviado'] = true if entregue.ja_enviado
    json_do_plano(entregue.cotacao, entregue.cotacao.plano(chave), extra)
  end

  def entrega
    SeguroAuto::EntregaDoPlanoAuto.new(cliente: cliente, delivery: delivery, conversa: conversa)
  end

  # Nunca `plano` nem `pedido` como nome de método: `plano` é o parâmetro; `pedido` é do `Native::Base` (T12 correção 2).
  def chave
    params['plano'].to_s.strip
  end
end
