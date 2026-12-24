# O AGENTE CONHECE O SEGURO DO CLIENTE (#4030): a ferramenta com que ele consulta, na carteira de seguros da corretora, os
# seguros de quem está falando com ele. Quem confere a pessoa é Carteira::ClienteDoNumero, e quem monta a resposta,
# Carteira::SegurosParaOAgente; aqui só a porta e o que o agente faz com cada resultado.
#
# A JORNADA: o agente chama com o que o cliente já mandou, ou sem nada. Número da ficha ou já reconhecido: os seguros voltam
# na hora. Senão, ele pede o CPF e a data de nascimento ou a placa, chama de novo e responde. Não bateu: confere com o cliente
# e, se não der, passa para a equipe com o caso explicado. São três rodadas no turno (`RodadasDoTurno`): a chamada vazia, a
# refeita com os dados que o cliente mandou e a das coberturas de um dos seguros.
#
# EMERGÊNCIA (#4066): a ajuda vem na hora, e o telefone da assistência sai só com a placa (`assistencia`,
# Carteira::AssistenciaPelaPlaca). Ela não muda a pergunta seguinte: a dúvida sobre o seguro segue a jornada de sempre.
#
# QUEM RECEBE (`com_seguros`, lido por `Agent#ferramentas_nativas`): o agente em que a corretora ligou a opção "Responder
# sobre o seguro do cliente" (`Autonomia::Agents::OpcaoDoSeguro`), na conta que tem a carteira. A flag `agente_conhece_seguro` da conta
# só faz a opção aparecer. Ficam de fora o interno, o Guia, o contratado e a Lia (que seguem a instrução do modelo deles) e o
# Copiloto (`Answerer#fora_do_atendimento?`).
#
# ONDE (`no_turno?`): no WhatsApp oficial, em que o número de quem escreve vem da Meta. Nos outros canais ela não
# aparece no texto nem na ligação (`Voz::Ferramentas::DoModelo`). O que muda por ser voz está em Voz::SeguroNaLigacao (#4147).
# Enquanto a corretora não tem nenhum seguro atual guardado, ela também não aparece: o agente pediria o CPF à toa
# (`Carteira::ClienteDoNumero.alguem_na_carteira?`).
#
# NO TESTAR não há cliente: ela responde com um seguro de exemplo (`Carteira::SeguroDeExemplo`), mesmo sem canal nem seguro guardado.
#
# O CPF, o nascimento e a placa que o modelo manda não vão a registro nenhum (`args_registraveis` vazio). Cada consulta deixa
# no log a conversa e o resultado (`consulta_de_seguro`), sem nada do cliente nem do seguro.
class Autonomia::Agents::Tools::Native::SegurosDoCliente < Autonomia::Agents::Tools::Native::Base
  SLUG = 'seguros_do_cliente'.freeze
  FLAG = 'agente_conhece_seguro'.freeze

  # Vai na frente de toda orientação em que o cliente fica sem os seguros.
  EMERGENCIA = 'Se nesta mensagem ele precisa de socorro agora (bateu, foi roubado, o carro parou), ajude já: com ' \
               '`assistencia` aqui, passe o telefone dela; sem ela, diga que com a placa do carro você procura o telefone, sem ' \
               'falar de CPF. Se já consultou com a placa e o telefone não veio, use o do site oficial ou do seu material para a ' \
               'seguradora dele. Só chame a equipe se não achar o telefone ou se ele pedir. Se ele já teve o socorro e agora ' \
               'pergunta outra coisa, siga o resto: '.freeze
  ORIENTACOES = {
    outro_canal: 'Por este canal não dá para saber quem é o cliente. Não peça documento: passe para a equipe, com o que ele quer ' \
                 'saber. Se ele precisa de socorro agora, ajude antes e ache o telefone de assistência da seguradora que ele disser.',
    precisa_confirmar: "#{EMERGENCIA}ainda não sabemos quem escreve deste número. Peça, numa mensagem só e com naturalidade, " \
                       'o CPF (escrito ou em foto do documento) e a data de nascimento ou a placa do carro. O que ele já mandou ' \
                       'nesta ou em outra conversa vale: não peça de novo, consulte com isso e peça só o que falta. Se o ' \
                       'seguro é de uma empresa, não peça nada: passe para a equipe.',
    falta_cpf: "#{EMERGENCIA}falta o CPF. Se ele já mandou o CPF, não peça: consulte de novo com o CPF e este dado. Se não " \
               'mandou, peça só o CPF, escrito ou em foto do documento.',
    empresa: "#{EMERGENCIA}este número não está na ficha do seguro dessa empresa. Não peça outro documento: passe para a equipe, " \
             'com o que o cliente quer saber.',
    cpf_invalido: "#{EMERGENCIA}esse CPF tem um número errado. Peça para o cliente conferir e mandar de novo.",
    cpf_nao_escrito: "#{EMERGENCIA}não achamos esse CPF no que este número mandou. Peça para o cliente escrever o CPF dele; se ele " \
                     'mandou foto, diga que não deu para ler bem. O outro dado que ele já mandou, não peça de novo.',
    falta_dado: "#{EMERGENCIA}falta a data de nascimento ou a placa do carro. Se ele já mandou uma das duas, consulte de novo com ela " \
                'e o CPF. Se não, peça uma das duas, sem pedir o CPF de novo.',
    dado_invalido: "#{EMERGENCIA}a data de nascimento ou a placa veio incompleta ou com um caractere errado. Peça para ele " \
                   'conferir só esse dado, sem pedir o CPF de novo.',
    nao_bateu: "#{EMERGENCIA}os dados não bateram. Peça para ele conferir o CPF e o outro dado, sem escrever os números dele; ele " \
               'também pode mandar o dado que faltou (nascimento ou placa). Só consulte de novo com dado diferente. Se ele já ' \
               'conferiu e disse que está certo, passe para a equipe com o que ele quer saber. Não diga que ele não tem seguro ' \
               'nem que o CPF não existe.',
    muitas_tentativas: "#{EMERGENCIA}os dados não bateram várias vezes. Não peça de novo: diga que a equipe vai olhar e passe " \
                       'para ela, com o que o cliente quer saber.',
    sem_seguro: "#{EMERGENCIA}sabemos quem é o cliente, e a corretora não tem seguro atual guardado para ele aqui. Diga que a " \
                'equipe vai conferir e passe para ela, com o que ele quer saber.',
    a_conferir: "#{EMERGENCIA}há seguro na ficha dele, e a equipe precisa conferir antes de responder. Não peça documento nem placa e " \
                'não diga que ele não tem seguro: diga que a equipe já vai responder e passe para ela, com o que ele quer saber.',
    lendo: 'Deu certo, e a resposta já está a caminho: a apólice está sendo lida, e em um ou dois minutos você volta a falar com ele, ' \
           'sozinho, com a cobertura e a franquia. Por isso, agora, não consulte de novo e não chame a equipe. Diga só, numa frase, ' \
           'que está olhando a apólice dele e já responde por aqui. Não diga que não achou nem que não conseguiu confirmar. Se ele ' \
           'perguntou outra coisa que está aqui (até quando vale, preço, seguradora), responda. Se ele precisa de socorro agora, ' \
           'passe o telefone de `assistencia` ou, sem ele, o do site oficial da seguradora.',
    seguros: 'Estes são os seguros do cliente. Responda só o que ele perguntou, com estes dados e em palavras simples, dizendo de ' \
             'qual carro ou bem é o seguro. Se ele falou de um carro ou bem que não está aqui, diga qual você achou e pergunte, ' \
             'uma vez só, se é desse que ele fala: se for, responda; se ele disser que é outro, não peça mais dados e passe para ' \
             'a equipe. Placa que não bate costuma ser engano: se foi só ela, há um carro só aqui e ele seguir sem dizer que é ' \
             'outro, responda por esse carro, dizendo qual é, sem voltar na placa nem chamar a equipe por causa dela. Com mais ' \
             'de um carro aqui e sem dar para saber de qual ele fala, não escolha: pergunte. Com `ha_mais`, ele tem outros ' \
             'seguros que não aparecem aqui: aí a placa que não bate vai para a equipe. ' \
             'Batida, roubo ou guincho agora: ajude e passe na hora o telefone da assistência: o de `assistencia`, se veio (é o do ' \
             'carro da placa que ele mandou), ou o de `coberturas`; senão, use o do seu material ou o do site oficial da ' \
             'seguradora. Só chame a equipe se não achar o telefone (não invente) ou se ele pedir. ' \
             'Cobertura e franquia: responda pelo que está em `coberturas`, dizendo o limite e a franquia quando houver, e também a ' \
             'pergunta de cobertura que você disse que já respondia. A que não ' \
             'está lá, não deduza: diga que não achou isso na apólice e passe a pergunta para a equipe. Quando `coberturas` diz ' \
             'para consultar de novo, consulte com o número do `seguro` de que ele fala; se não souber qual é, pergunte. Ter a ' \
             'cobertura não é promessa de pagamento: quem decide cada caso é a seguradora. Parcela não está aqui: é com a equipe.'
  }.freeze

  class << self
    def escreve? = false

    def slug = SLUG

    def tool_name
      'Consultar os seguros do cliente'
    end

    def description
      'Mostra os seguros que este cliente tem com a corretora: seguradora, número da apólice, o que está segurado, quando ' \
        'começa e termina, situação, preço, coberturas e franquia. ' \
        'Quem bateu o carro, foi roubado ou precisa de guincho agora: consulte sempre, antes de responder e antes de chamar a ' \
        'equipe, com a placa se ele disse. É por aqui que você acha o telefone da assistência e ajuda na hora. ' \
        'Use também quando ele perguntar do seguro dele ou disser algo ' \
        'que dependa dele (vencimento, renovação, o que está coberto, quanto é a franquia), mesmo logo depois de um pedido de ' \
        'socorro. Se ele já mandou o CPF ou o outro dado, escrito ou em foto, mande na primeira chamada. Se não mandou, chame ' \
        'sem nenhum dado: número já conhecido traz os seguros na hora, e para o novo a resposta diz o que pedir. ' \
        'Se você já disse qual carro achou e ele respondeu que é outro, não peça a placa: passe para a equipe. ' \
        'Quando a resposta vem com `situacao` "lendo", você sabe responder e só falta um minuto: a cobertura chega sozinha e você ' \
        'fala de novo com ele. Diga que está olhando a apólice e já responde. Nesse caso não é "não sei": não chame a equipe.'
    end

    def params
      [
        { 'name' => 'cpf', 'type' => 'string', 'required' => false,
          'description' => 'O CPF (ou o CNPJ) que o próprio cliente mandou, escrito ou em foto, agora ou antes. null se ele não mandou.' },
        { 'name' => 'nascimento', 'type' => 'string', 'required' => false,
          'description' => 'A data de nascimento que ele mandou, AAAA-MM-DD. null se ele não mandou.' },
        { 'name' => 'placa', 'type' => 'string', 'required' => false,
          'description' => 'A placa do carro que ele mandou. null se ele não mandou.' },
        { 'name' => 'seguro', 'type' => 'string', 'required' => false,
          'description' => 'O número em `seguro`, na resposta desta consulta, do que você quer ver as coberturas. null na primeira vez.' },
        { 'name' => 'cobertura', 'type' => 'boolean', 'required' => false,
          'description' => 'true quando ele quer saber de cobertura, franquia, limite ou assistência, ou está cobrando essa resposta. ' \
                           'false para o resto: vencimento, preço, seguradora, socorro.' }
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
      opcao = ::Autonomia::Agents::OpcaoDoSeguro
      return slugs unless opcao.ligada?(agent) && opcao.cabe?(agent) && ligada?(agent.account)
      return slugs if agent.persisted? && agent.tools.exists?(slug: SLUG)

      (Array(slugs) + [SLUG]).uniq
    end

    def na_conversa?(conversation)
      ::Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)
    end

    # A consulta aparece nesta conversa (`Answerer#fora_do_atendimento?`).
    def no_turno?(conversation)
      na_conversa?(conversation) && ::Carteira::ClienteDoNumero.alguem_na_carteira?(conversation.account)
    end
  end

  def call
    return exemplo if conversa.nil?
    return resposta(:outro_canal) unless self.class.na_conversa?(conversa)

    cliente = ::Carteira::ClienteDoNumero.new(conversa.account, conversa.contact_inbox, ouvido: delivery.ouvido)
    resultado = confirmar(cliente)
    resultado == :confirmado ? seguros_do(cliente) : sem_os_seguros(ou_com_a_equipe(resultado, cliente))
  end

  private

  def conversa = delivery&.conversation

  # O Testar: responde como responderia ao cliente já reconhecido.
  def exemplo
    orientacao = "#{::Carteira::SeguroDeExemplo::TESTE}#{ORIENTACOES.fetch(:seguros)}"
    { situacao: :seguros, orientacao: orientacao, **::Carteira::SeguroDeExemplo.call(agent.account) }.to_json
  end

  # Sem CPF no pedido, vale o que já se sabe do número (`seguros_do`). Com o outro dado sozinho (ele mandou a placa numa
  # mensagem e o CPF noutra, e o modelo passou só o segundo), vale o CPF que o número já mandou.
  def confirmar(cliente)
    outro_dado = { nascimento: params['nascimento'], placa: params['placa'] }
    return cliente.confirmar(cpf: params['cpf'], **outro_dado) if params['cpf'].present?
    return :confirmado if outro_dado.values.none?(&:present?) || cliente.seguros

    cliente.confirmar_com_o_que_ja_disse(**outro_dado)
  end

  def seguros_do(cliente)
    apolices = cliente.seguros
    return sem_os_seguros(ou_com_a_equipe(cliente.bloqueado? ? :muitas_tentativas : :precisa_confirmar, cliente)) if apolices.nil?

    seguros, dados = ::Autonomia::Agents::Voz::SeguroNaLigacao.consultar(delivery, volta: method(:voltar_com)) { para_o_agente(apolices) }
    dele = { **dados, **cliente.atencao(apolices) }
    return sem_os_seguros(dele.key?(:atencao) ? :a_conferir : :sem_seguro) if dele[:seguros].empty?

    volta_da_cobertura(seguros)
    @reconhecido = cliente.documento ? :cpf : :ficha
    resposta(seguros.lendo ? :lendo : :seguros, hoje: ::Carteira::Selo.hoje(conversa.account).iso8601, **dele, **assistencia)
  end

  # Quando pedir outro dado não resolve, a equipe confere. Vem depois da confirmação: o CPF pode achar o seguro noutra ficha.
  def ou_com_a_equipe(situacao, cliente)
    return situacao if %i[empresa muitas_tentativas].include?(situacao)

    cliente.so_com_a_equipe? ? :a_conferir : situacao
  end

  # No turno da volta não se promete outra.
  def para_o_agente(apolices)
    ::Carteira::SegurosParaOAgente.new(conversa.account, apolices, seguro: params['seguro'], placa: params['placa'],
                                                                   cobertura: perguntou_da_cobertura?,
                                                                   conversa: (conversa unless delivery.turno_de_evento?))
  end

  def perguntou_da_cobertura? = params['cobertura'] == true

  # A apólice está sendo lida: o agente volta sozinho com a resposta. Se já foi lida, este turno responde, e a volta não repete.
  def volta_da_cobertura(seguros)
    return voltar_com(seguros.lendo) if seguros.lendo
    return if seguros.lida.nil?

    evento = ::Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(seguros.lida)
    return evento.entregue!(conversa, delivery.quem_respondeu) if perguntou_da_cobertura? && !delivery.turno_de_evento?

    delivery.cobertura_em_maos! if delivery.turno == evento.marca && seguros.lida.coberturas['linhas'].any?
  end

  # Sem mensagem de origem (o turno da passagem), conta a última que o turno leu: quem da equipe escreveu antes não cala a volta, e quem
  # escreve enquanto a IA pensa, sim. Na ligação não há turno escrito: conta a última da conversa.
  def voltar_com(apolice)
    job = ::Autonomia::Agents::Operate::CoberturaLidaJob
    pedido = { 'agente' => agent.id, 'apolice' => apolice.id, 'pedida_em' => apolice.coberturas_pedidas_em.to_i,
               'mensagem' => delivery.origin_message_id || delivery.janela.max || conversa.messages.maximum(:id) }
    job.set(wait: job::ESPERA).perform_later(conversa.id, pedido)
    ::Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).prometida!(conversa, ligacao: delivery.ligacao)
  end

  def sem_os_seguros(situacao) = resposta(situacao, **assistencia)

  # O telefone da assistência do carro da placa, saiba-se ou não quem é o cliente.
  def assistencia
    { assistencia: ::Carteira::AssistenciaPelaPlaca.new(conversa.account, params['placa'], conversa.contact_inbox).call }.compact
  end

  def resposta(situacao, **dados)
    anotar(situacao, dados) if conversa
    return ::Autonomia::Agents::Voz::SeguroNaLigacao.resposta(situacao, dados) if delivery.na_ligacao?

    { situacao: situacao, orientacao: ORIENTACOES.fetch(situacao), **dados }.to_json
  end

  # assistencia: saiu algum telefone. reconhecido: pela ficha ou pelo CPF.
  def anotar(situacao, dados)
    fatos = { conversation_id: conversa.id, agent: agent.id, situacao: situacao, reconhecido: @reconhecido, voz: (true if delivery.na_ligacao?) }
    ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:consulta_de_seguro, assistencia: dados.dig(:assistencia, :telefones).present?, **fatos)
  end
end
