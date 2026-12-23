# O AGENTE CONHECE O SEGURO DO CLIENTE (#4030): a ferramenta com que ele consulta, na carteira de seguros da corretora, os
# seguros de quem está falando com ele. Quem confere a pessoa é Carteira::ClienteDoNumero, e quem monta a resposta,
# Carteira::SegurosParaOAgente; aqui só a porta e o que o agente faz com cada resultado.
#
# A JORNADA: o agente chama com o que o cliente já escreveu, ou sem nada. Número já reconhecido: os seguros voltam na hora.
# Senão, ele pede o CPF e a data de nascimento ou a placa, chama de novo e responde. Não bateu: confere uma vez com o
# cliente e passa para a equipe com o caso explicado. Emergência não espera confirmação nenhuma. São três rodadas no turno
# (`RodadasDoTurno`): a chamada vazia, a refeita com os dados que o cliente mandou e a das coberturas de um dos seguros.
#
# QUEM RECEBE (`com_seguros`, lido por `Agent#ferramentas_nativas`): com a flag `agente_conhece_seguro` na conta que tem a
# carteira, o agente da própria conta que fala com o cliente. Ficam de fora o interno, o Guia, o contratado e a Lia (que
# seguem a instrução do modelo deles) e o Copiloto (`Answerer#fora_do_atendimento?`).
#
# ONDE (`na_conversa?`): no WhatsApp oficial, em que o número de quem escreve vem da Meta. Nos outros canais ela não
# aparece no texto. Na ligação ela não vai (`Voz::Ferramentas::DoModelo`), e chamada mesmo assim responde que ali não dá.
#
# O CPF, o nascimento e a placa que o modelo manda não vão a registro nenhum (`args_registraveis` vazio).
class Autonomia::Agents::Tools::Native::SegurosDoCliente < Autonomia::Agents::Tools::Native::Base
  SLUG = 'seguros_do_cliente'.freeze
  FLAG = 'agente_conhece_seguro'.freeze

  # Vai na frente de toda orientação em que o cliente fica sem os seguros: a que pede algo a ele e a que passa para a equipe,
  # que pode não estar ali na hora.
  EMERGENCIA = 'Se ele bateu o carro, foi roubado ou precisa de socorro agora, não peça documento: ajude, ache o telefone de ' \
               'assistência da seguradora que ele disser e chame a equipe. '.freeze
  ORIENTACOES = {
    teste: 'Este é um teste, sem cliente de verdade: não há seguro para consultar. No atendimento, esta consulta traz os ' \
           'seguros do cliente depois que ele confirma quem é. Siga sem ela e não invente.',
    outro_canal: "#{EMERGENCIA}Por este canal não dá para confirmar quem é o cliente. Não peça documento: passe para a equipe, " \
                 'com o que ele quer saber.',
    precisa_confirmar: "#{EMERGENCIA}Ainda não sabemos quem escreve deste número. Peça, numa mensagem só e com naturalidade, " \
                       'o CPF escrito (não em foto) e a data de nascimento ou a placa do carro. Se ele já escreveu os dois há ' \
                       'pouco, não peça: consulte de novo com eles. Dado de conversa antiga ou do histórico não ' \
                       'vale. Se o seguro é de uma empresa, não peça nada: passe para a equipe.',
    falta_cpf: "#{EMERGENCIA}Faltou o CPF na consulta. Se ele já escreveu o CPF há pouco, não peça: consulte de novo com o CPF e " \
               'este dado. Se não escreveu, peça só o CPF.',
    empresa: "#{EMERGENCIA}O seguro de empresa é respondido pela equipe. Não peça outro documento: passe para ela, com o que o " \
             'cliente quer saber.',
    cpf_invalido: "#{EMERGENCIA}Esse CPF tem um número errado. Peça para o cliente conferir e mandar de novo.",
    cpf_nao_escrito: "#{EMERGENCIA}Esse CPF não foi escrito agora por este número. Peça para o cliente escrever o CPF dele em " \
                     'texto, com a data de nascimento ou a placa do carro.',
    falta_dado: "#{EMERGENCIA}Falta a data de nascimento ou a placa do carro. Peça uma das duas, sem pedir o CPF de novo.",
    dado_invalido: "#{EMERGENCIA}A data de nascimento ou a placa veio incompleta ou com um caractere errado. Peça para ele " \
                   'conferir só esse dado, sem pedir o CPF de novo.',
    nao_bateu: "#{EMERGENCIA}Os dados não bateram. Peça para ele conferir o CPF e o outro dado, uma vez só, sem escrever os " \
               'números dele; ele também pode mandar o dado que faltou (nascimento ou placa). Só consulte de novo com dado ' \
               'diferente. Se já pediu para conferir, passe para a equipe com o que ele quer saber. Não diga que ele não tem ' \
               'seguro nem que o CPF não existe.',
    muitas_tentativas: "#{EMERGENCIA}Os dados não bateram várias vezes. Não peça de novo: diga que a equipe vai olhar e passe " \
                       'para ela, com o que o cliente quer saber.',
    sem_seguro: "#{EMERGENCIA}O cliente está confirmado, e a corretora não tem seguro atual guardado para ele aqui. Diga que a " \
                'equipe vai conferir e passe para ela, com o que ele quer saber.',
    seguros: 'Estes são os seguros do cliente. Responda só o que ele perguntou, com estes dados e em palavras simples, dizendo de ' \
             'qual carro ou bem é o seguro. Se ele falou de um carro ou bem que não está aqui, diga qual você achou e pergunte, ' \
             'uma vez só, se é desse que ele fala: se for, responda; se ele disser que é outro, não peça mais dados e passe para ' \
             'a equipe. Placa que não bate costuma ser engano: se foi só ela, há um carro só aqui e ele seguir sem dizer que é ' \
             'outro, responda por esse carro, dizendo qual é, sem voltar na placa nem chamar a equipe por causa dela. Com mais ' \
             'de um carro aqui e sem dar para saber de qual ele fala, não escolha: pergunte. Com `ha_mais`, ele tem outros ' \
             'seguros que não aparecem aqui: aí a placa que não bate vai para a equipe. ' \
             'Batida, roubo ou guincho agora não espera essa pergunta: ajude e chame a equipe na hora. ' \
             'Cobertura e franquia: responda pelo que está em `coberturas`, dizendo o limite e a franquia quando houver. A que não ' \
             'está lá, não deduza: diga que não achou isso na apólice e passe a pergunta para a equipe. Quando `coberturas` diz ' \
             'para consultar de novo, consulte com o número do `seguro` de que ele fala; se não souber qual é, pergunte. Ter a ' \
             'cobertura não é promessa de pagamento: quem decide cada caso é a seguradora. Parcela não está aqui: é com a equipe. ' \
             'O telefone da seguradora também está em `coberturas` quando a apólice traz; senão, use o do seu material ou o do ' \
             'site oficial dela. Se não achar, não invente e chame a equipe.'
  }.freeze

  class << self
    def escreve? = false

    def slug = SLUG

    def tool_name
      'Consultar os seguros do cliente'
    end

    def description
      'Mostra os seguros que este cliente tem com a corretora: seguradora, número da apólice, o que está segurado, quando ' \
        'começa e termina, situação, preço, coberturas e franquia. Use quando ele perguntar do seguro dele ou disser algo ' \
        'que dependa dele (vencimento, renovação, o que está coberto, quanto é a franquia). Se ele acabou de escrever o ' \
        'CPF e o outro dado, mande os dois já na primeira chamada. Se não escreveu, chame sem nenhum dado: número já ' \
        'conhecido traz os seguros na hora, e para o novo a resposta diz o que pedir. Mande a placa que ele escreveu. ' \
        'Se você já disse qual carro achou e ele respondeu que é outro, não peça a placa: passe para a ' \
        'equipe. Quem bateu o carro, foi roubado ou precisa de guincho agora: consulte logo, sem nenhum dado, porque a resposta pode trazer o ' \
        'telefone da assistência; se não trouxer, ajude sem pedir documento.'
    end

    def params
      [
        { 'name' => 'cpf', 'type' => 'string', 'required' => false,
          'description' => 'O CPF (ou o CNPJ, se ele mandou) que o próprio cliente escreveu nesta conversa, mesmo antes. null se ele não mandou.' },
        { 'name' => 'nascimento', 'type' => 'string', 'required' => false,
          'description' => 'A data de nascimento que ele mandou, AAAA-MM-DD. null se ele não mandou.' },
        { 'name' => 'placa', 'type' => 'string', 'required' => false,
          'description' => 'A placa do carro que ele mandou. null se ele não mandou.' },
        { 'name' => 'seguro', 'type' => 'string', 'required' => false,
          'description' => 'O número em `seguro`, na resposta desta consulta, do que você quer ver as coberturas. null na primeira vez.' }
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
    return resposta(:outro_canal) if delivery.na_ligacao? || !self.class.na_conversa?(conversa)

    cliente = ::Carteira::ClienteDoNumero.new(conversa.account, conversa.contact_inbox)
    resultado = confirmar(cliente)
    resultado == :confirmado ? seguros_do(cliente, conversa.account) : resposta(resultado)
  end

  private

  # Sem CPF no pedido, vale o que já se sabe do número (`seguros_do`).
  def confirmar(cliente)
    return sem_cpf(cliente) if params['cpf'].blank?

    cliente.confirmar(cpf: params['cpf'], nascimento: params['nascimento'], placa: params['placa'])
  end

  # Ele mandou a placa ou o nascimento numa mensagem e o CPF noutra, e o modelo passou só o segundo.
  def sem_cpf(cliente)
    com_outro_dado = params['nascimento'].present? || params['placa'].present?
    com_outro_dado && !cliente.bloqueado? && cliente.documento.nil? ? :falta_cpf : :confirmado
  end

  def seguros_do(cliente, account)
    documento = cliente.documento
    return resposta(cliente.bloqueado? ? :muitas_tentativas : :precisa_confirmar) if documento.nil?

    dele = ::Carteira::SegurosParaOAgente.new(account, documento, seguro: params['seguro'], placa: params['placa']).call
    return resposta(:sem_seguro) if dele[:seguros].empty?

    resposta(:seguros, hoje: ::Carteira::Selo.hoje(account).iso8601, **dele)
  end

  def resposta(situacao, **dados)
    { situacao: situacao, orientacao: ORIENTACOES.fetch(situacao), **dados }.to_json
  end
end
