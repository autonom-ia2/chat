# SIMULAR SEGURO AUTO (#3273, T13): o preço ANUAL de um plano da última cotação de auto com as coberturas que o cliente
# quer trocar (carro reserva, franquia, valores de terceiros, assistências), sem cotação nova (exemplo 5 do HTML). Só lê
# na Justos (`POST /pricing`, repetível): nenhum PUT, nenhum PDF, nada ao cliente. A simulação fica guardada na cotação
# como `ajuste_N`, para o cliente escolhê-la depois (`escolher_plano_seguro_auto`) e para `manter_plano` (R-C3).
#
# ORDEM: sem cotação deste agente na conversa recusa; cotação vencida recusa (o preço dela não vale mais); `plano_base`
# que a cotação não tem recusa com as chaves (`LeituraDaCotacaoAuto`). Depois a `SimulacaoDoAuto`. O 4xx no preço (a
# combinação não existe para este carro) não é recusa: nada é guardado e o modelo lê o aviso, como o personalizado da
# cotação (T12 correção 1). A falha da Justos passa por `FalhasDoAuto`. Não escreve na Justos, por isso roda mais de
# uma vez no turno (`escreve?` falso; a `UmaEscritaPorTurno` só trava a que escreve, R-P21). A proposta já gerada não é
# conferida aqui: a simulação não muda nada na Justos (contrato T13; a instrução não a chama depois da proposta).
class Autonomia::Agents::Tools::Native::SimularSeguroAuto < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto

  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  TEXTO_SEM_COMBINACAO = 'A Justos não tem essa combinação de coberturas para este carro, e nada mudou. Diga isso ao ' \
                         'cliente em uma frase e ofereça o plano mais perto do que ele pediu.'.freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # LÊ: só o preço na Justos (nada gravado nela, nada ao cliente); a simulação guardada na cotação é nossa.
    def escreve? = false

    def slug
      'simular_seguro_auto'
    end

    def tool_name
      'Simular seguro auto'
    end

    def description
      'Simula, sobre um plano da última cotação de auto desta conversa, as coberturas que o cliente quer trocar e devolve ' \
        'o preço ANUAL novo, à vista e parcelado, e as coberturas. Não grava na Justos nem manda PDF; a simulação fica ' \
        'guardada com a chave `ajuste_N`. Para o cliente receber o PDF de um plano, chame `escolher_plano_seguro_auto`. ' \
        'Pode chamar mais de uma vez. Nunca invente preço nem cobertura.'
    end

    def args_registraveis
      %w[plano_base coberturas]
    end

    def params
      [
        { 'name' => 'plano_base', 'type' => 'string', 'required' => true,
          'description' => 'A chave do plano da última cotação sobre o qual simular (completo, terceiros, roubo_e_furto, ' \
                           'personalizado ou ajuste_N), como veio em `planos`.' },
        { 'name' => 'coberturas', 'type' => 'object', 'required' => true,
          'description' => 'Só o que o cliente quer diferente do plano base; o resto vai como null.',
          'properties' => SeguroAuto::ParametrosDaCotacaoAuto::COBERTURAS }
      ]
    end
  end

  def call
    cotacao = ultima_cotacao_auto
    return recusa_sem_cotacao_auto if cotacao.nil?
    return recusa_da_cotacao_vencida if cotacao.vencida?

    base = cotacao.plano(plano_base)
    return recusa_do_plano_inexistente(cotacao, 'plano_base') if base.nil?

    simular(cotacao, base)
  rescue Justos::Cliente::Erro => e
    falhou(e)
  end

  private

  def simular(cotacao, base)
    gravada, plano = SeguroAuto::SimulacaoDoAuto.new(cliente: cliente, cotacao: cotacao).simular(base, coberturas)
    return sem_combinacao(cotacao) if plano.nil?

    json_do_plano(gravada, plano, { 'ajustes' => Array(plano['ajustes']) })
  end

  # A Justos recusou a combinação: o modelo lê o aviso, sem recusa; o log leva só os ids (R-P9).
  def sem_combinacao(cotacao)
    Rails.logger.info("[autonomia][seguro_auto] simulacao_sem_combinacao conv=#{conversa.id} cotacao=#{cotacao.id}")
    JSON.generate({ 'aviso' => TEXTO_SEM_COMBINACAO })
  end

  def plano_base
    params['plano_base'].to_s.strip
  end

  def coberturas
    params['coberturas'].is_a?(Hash) ? params['coberturas'].compact : {}
  end
end
