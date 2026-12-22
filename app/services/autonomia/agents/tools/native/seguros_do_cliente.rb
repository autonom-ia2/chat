# O AGENTE CONHECE O SEGURO DO CLIENTE (#4030): a ferramenta com que ele consulta, na carteira de seguros da corretora, os
# seguros de quem está falando com ele. Quem confere a pessoa é Carteira::ClienteDoNumero, e quem monta a resposta,
# Carteira::SegurosParaOAgente; aqui só a porta e o que o agente faz com cada resultado.
#
# A JORNADA: o agente chama sem nada. Número já reconhecido: os seguros voltam na hora. Senão, ele pede o CPF e a data de
# nascimento ou a placa, chama de novo e responde. Não bateu: confere uma vez com o cliente e passa para a equipe com o
# caso explicado. Emergência não espera confirmação nenhuma.
#
# QUEM RECEBE (`com_seguros`, lido por `Agent#ferramentas_nativas`): com a flag `agente_conhece_seguro` na conta que tem a
# carteira, o agente da própria conta que fala com o cliente. Ficam de fora o interno, o Guia, o contratado e a Lia (que
# seguem a instrução do modelo deles) e o Copiloto (`Answerer#fora_do_atendimento?`).
#
# ONDE (`na_conversa?`): no WhatsApp oficial, em que o número de quem escreve vem da Meta. Nos outros canais ela não
# aparece no texto, e na ligação responde que ali não dá.
#
# O CPF, o nascimento e a placa que o modelo manda não vão a registro nenhum (`args_registraveis` vazio).
class Autonomia::Agents::Tools::Native::SegurosDoCliente < Autonomia::Agents::Tools::Native::Base
  SLUG = 'seguros_do_cliente'.freeze
  FLAG = 'agente_conhece_seguro'.freeze

  ORIENTACOES = {
    teste: 'Este é um teste, sem cliente de verdade: não há seguro para consultar. No atendimento, esta consulta traz os ' \
           'seguros do cliente depois que ele confirma quem é. Siga sem ela e não invente.',
    outro_canal: 'Por este canal não dá para confirmar quem é o cliente. Não peça documento: passe para a equipe, com o ' \
                 'que ele quer saber.',
    precisa_confirmar: 'Ainda não sabemos quem escreve deste número. Peça, numa mensagem só e com naturalidade, o CPF e a ' \
                       'data de nascimento ou a placa do carro. Se ele já mandou os dois nesta conversa, chame de novo com eles.',
    cpf_invalido: 'Esse CPF tem um número errado. Peça para o cliente conferir e mandar de novo.',
    falta_dado: 'Falta a data de nascimento ou a placa do carro. Peça uma das duas, sem pedir o CPF de novo.',
    nao_bateu: 'Os dados não bateram com nenhum seguro que a corretora tem guardado. Repita para o cliente o que ele mandou e ' \
               'peça para conferir, uma vez só; ele também pode mandar o outro dado (nascimento ou placa). Se continuar sem ' \
               'bater, passe para a equipe com o que ele quer saber. Não diga que ele não tem seguro nem que o CPF não existe.',
    muitas_tentativas: 'Os dados não bateram várias vezes. Não peça de novo: diga que a equipe vai olhar e passe para ela, ' \
                       'com o que o cliente quer saber.',
    sem_seguro: 'O cliente está confirmado, e a corretora não tem seguro atual guardado para ele aqui. Diga que a equipe vai ' \
                'conferir e passe para ela, com o que ele quer saber.',
    seguros: 'Estes são os seguros do cliente. Responda só o que ele perguntou, com estes dados. Cobertura, franquia, parcela ' \
             'e telefone de assistência não estão aqui: não deduza; se ele perguntar, passe para a equipe com a pergunta.'
  }.freeze

  class << self
    def escreve? = false

    def slug = SLUG

    def tool_name
      'Consultar os seguros do cliente'
    end

    def description
      'Mostra os seguros que este cliente tem com a corretora: seguradora, número da apólice, o que está segurado, quando ' \
        'começa e termina, situação e preço. Use quando ele perguntar do seguro dele ou disser algo que dependa dele ' \
        '(vencimento, renovação, qual é a seguradora). Chame primeiro sem nenhum dado: se o número já for conhecido, os ' \
        'seguros vêm na hora; se não, a resposta diz o que pedir. Quem bateu o carro, foi roubado ou precisa de guincho ' \
        'agora é ajudado primeiro: não peça documento a essa pessoa.'
    end

    def params
      [
        { 'name' => 'cpf', 'type' => 'string', 'required' => false,
          'description' => 'O CPF que o próprio cliente escreveu nesta conversa. null se ele não mandou.' },
        { 'name' => 'nascimento', 'type' => 'string', 'required' => false,
          'description' => 'A data de nascimento que ele mandou, AAAA-MM-DD. null se ele não mandou.' },
        { 'name' => 'placa', 'type' => 'string', 'required' => false,
          'description' => 'A placa do carro que ele mandou. null se ele não mandou.' }
      ]
    end

    def available_for?(agent)
      ligada?(agent.account)
    end

    def ligada?(account)
      account.present? && account.feature_enabled?(FLAG) && ::Carteira::Acesso.liberada?(account)
    end

    # As nativas do agente com esta. Uma ferramenta da própria conta com o mesmo slug ganha: dois nomes iguais no pedido
    # derrubariam o turno.
    def com_seguros(agent, slugs)
      return slugs unless ligada?(agent.account) && atende_com_a_carteira?(agent)
      return slugs if agent.persisted? && agent.tools.exists?(slug: SLUG)

      (Array(slugs) + [SLUG]).uniq
    end

    def na_conversa?(conversation)
      ::Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)
    end

    private

    def atende_com_a_carteira?(agent)
      !agent.actuation_internal? && !agent.contratado? && agent.agent_type != 'insurance_quote' && agent.config.to_h['system_key'].blank?
    end
  end

  def call
    conversa = delivery&.conversation
    return resposta(:teste) if conversa.nil?
    return resposta(:outro_canal) unless self.class.na_conversa?(conversa)

    cliente = ::Carteira::ClienteDoNumero.new(conversa.account, conversa.contact_inbox)
    if params['cpf'].present?
      resultado = cliente.confirmar(cpf: params['cpf'], nascimento: params['nascimento'], placa: params['placa'])
      return resposta(resultado) unless resultado == :confirmado
    end
    seguros_de(conversa.account, cliente.documento)
  end

  private

  def seguros_de(account, documento)
    return resposta(:precisa_confirmar) if documento.nil?

    seguros = ::Carteira::SegurosParaOAgente.new(account, documento).call
    return resposta(:sem_seguro) if seguros.empty?

    resposta(:seguros, hoje: ::Carteira::Selo.hoje(account).iso8601, seguros: seguros)
  end

  def resposta(situacao, **dados)
    { situacao: situacao, orientacao: ORIENTACOES.fetch(situacao), **dados }.to_json
  end
end
