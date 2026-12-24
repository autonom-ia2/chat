# O Guia CONSULTANDO o formato de uma ação antes de montar o corpo (#900).
#
# Antes ele chutava nome de campo. Na conta 18, ao criar uma função
# personalizada, mandou uma permissão que não existe; a plataforma descartou
# calada e respondeu 200. O formato sai do próprio código
# (`Autonomia::Guide::Formatos`): envelope, campos, tipos, obrigatórios e os
# valores que cada lista aceita. Não chama a plataforma nem muda nada.
class Autonomia::Agents::Tools::Native::GuiaFormato < Autonomia::Agents::Tools::Native::Base
  class << self
    # #2918: LÊ (lê o formato de uma ação). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = false

    def slug
      'formato_da_acao'
    end

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[acao campo]
    end

    def description
      'Diz o que uma ação de escrita aceita: onde vão os campos, quais existem, de que tipo, quais são ' \
        'obrigatórios e quais valores cada lista aceita. Consulte ANTES de executar_acao ou propor_acao e ' \
        'monte o corpo só com o que vier aqui. Não muda nada na conta.'
    end

    def params
      [
        { 'name' => 'acao', 'type' => 'string',
          'description' => 'A ação, em linguagem de rota: "POST custom_roles", "PATCH inboxes/:id", ' \
                           '"POST crm/pipelines".' },
        { 'name' => 'campo', 'type' => 'string', 'required' => false,
          'description' => 'Só um campo JSON da ação, ou um ramo dele, quando o resumo mandar pedir: "actions", ' \
                           '"actions.send_email_to_team", "steps.action_config.move_stage".' }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil?

    acao = @params['acao'].to_s.strip
    return ::Autonomia::Guide::Acoes.so_na_tela(acao) if ::Autonomia::Guide::Acoes::SO_NA_TELA.key?(acao)
    return fora_do_catalogo(acao) unless @operador.acoes.catalogo.include?(acao)

    campo = @params['campo'].to_s.strip.presence
    formato = ::Autonomia::Guide::Formatos.resumo_para_o_modelo(acao, campo: campo, conta: @operador.account)
    return sem_formato(acao) if formato.nil?

    [formato, @operador.acoes.desfazivel?(acao) ? volta_em_parte(acao) : sem_volta].compact.join("\n")
  end

  private

  # Ação errada volta com as que existem para o recurso, como em executar_acao.
  def fora_do_catalogo(acao)
    existentes = ::Autonomia::Guide::Rotas.vizinhas(@operador.acoes.catalogo, acao)
    vizinhas = existentes.any? ? " Para isto, o que existe é: #{existentes.join(', ')}." : ''
    "\"#{acao}\" não é uma ação da plataforma.#{vizinhas}"
  end

  # Ação nova que ainda não passou pelo gerador. Não dá para afirmar nada.
  def sem_formato(acao)
    "Não tenho o formato de \"#{acao}\". Mande só os campos que a pessoa disse, com os nomes que a leitura " \
      'da conta mostra, e confira no retorno o que foi gravado.'
  end

  def sem_volta
    'Esta ação não tem desfazer: use propor_acao, para a pessoa confirmar na tela.'
  end

  # #4085: dito antes de fazer, para a pessoa não descobrir só na hora de desfazer.
  def volta_em_parte(acao)
    fica = ::Autonomia::Guide::ClassesDasAcoes::O_QUE_FICA[acao]
    return if fica.nil?

    "O desfazer desta ação não devolve tudo: #{fica}\nSe o que fica muda algo para a pessoa, diga a ela em uma frase " \
      'simples, sem termo técnico. Se for só registro interno, não precisa.'
  end

  def recusa_sem_contexto
    'Não consigo consultar o formato agora porque não sei quem está pedindo.'
  end
end
