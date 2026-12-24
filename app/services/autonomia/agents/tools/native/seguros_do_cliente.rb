# O AGENTE CONHECE O SEGURO DO CLIENTE (#4030): a ferramenta com que ele consulta, na carteira de seguros da corretora, os
# seguros de quem está falando com ele. Quem confere a pessoa é Carteira::ClienteDoNumero, e quem monta a resposta,
# Carteira::SegurosParaOAgente; aqui só a porta e o que o agente faz com cada resultado.
#
# A JORNADA: o agente chama com o que o cliente já mandou, ou sem nada. Número da ficha ou já reconhecido: os seguros voltam
# na hora. Senão, ele pede o CPF e a data de nascimento ou a placa, chama de novo e responde. Não bateu: confere com o cliente
# e, se não der, passa para a equipe com o caso explicado. São três rodadas no turno (`RodadasDoTurno`): a chamada vazia, a
# refeita com os dados que o cliente mandou e a das coberturas de um dos seguros.
#
# "ME MANDA A APÓLICE" (#4146): com `pdf`, o PDF do seguro dele sai junto com a resposta (`EntregaDaApolice`, que confere tudo de
# novo na hora de postar). `escreve?` continua falso: a trava de uma escrita por turno tiraria a consulta seguinte, e chamar duas
# vezes no turno marca um arquivo só.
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
# aparece no texto. Na ligação ela não vai (`Voz::Ferramentas::DoModelo`), e chamada mesmo assim responde que ali não dá.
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
  LEITURAS = ::Carteira::Coberturas

  include Orientacoes

  MANDAR_DE_NOVO = 'mandar_de_novo'.freeze
  PDFS = ['mandar', MANDAR_DE_NOVO].freeze
  PDF_VAI_JUNTO = 'o PDF deste seguro%<bem>s vai agora, junto com a sua resposta: diga isso numa frase curta'.freeze
  PDF_JA_FOI = 'o PDF já foi nesta conversa há poucos minutos: diga que está logo acima. Se ele já disse que não chegou, consulte de ' \
               'novo com `pdf` "mandar_de_novo"'.freeze
  PDF_NO_TESTE = 'neste teste o arquivo não sai: diga que manda o PDF, como diria ao cliente no WhatsApp'.freeze

  class << self
    def escreve? = false

    def slug = SLUG

    def tool_name
      'Consultar os seguros do cliente'
    end

    def description
      'Mostra os seguros que este cliente tem com a corretora: seguradora, número da apólice, o que está segurado, quando ' \
        'começa e termina, situação, preço, parcelas, coberturas e franquia. Também manda o PDF da apólice para ele, com `pdf`. ' \
        'Quem bateu o carro, foi roubado ou precisa de guincho agora: consulte sempre, antes de responder e antes de chamar a ' \
        'equipe, com a placa se ele disse. É por aqui que você acha o telefone da assistência e ajuda na hora. ' \
        'Use também quando ele pedir a apólice, perguntar do seguro dele ou disser algo que dependa dele (vencimento, renovação, ' \
        'parcela, o que está coberto, quanto é a franquia), mesmo logo depois de um pedido de socorro. ' \
        'Se ele já mandou o CPF ou o outro dado, escrito ou em foto, mande na primeira chamada. Se não mandou, chame ' \
        'sem nenhum dado: número já conhecido traz os seguros na hora, e para o novo a resposta diz o que pedir. ' \
        'Se você já disse qual carro achou e ele respondeu que é outro, não peça a placa: passe para a equipe. ' \
        'Quando a resposta vem com `situacao` "lendo", você sabe responder e só falta um minuto: a resposta chega sozinha e você ' \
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
          'description' => 'O número em `seguro`, na resposta desta consulta, de que ele quer a cobertura, a parcela ou o PDF. null na primeira.' },
        { 'name' => 'cobertura', 'type' => 'boolean', 'required' => false,
          'description' => 'true quando ele quer saber de cobertura, franquia, limite ou assistência, ou está cobrando essa resposta. ' \
                           'false para o resto: vencimento, preço, seguradora, socorro.' },
        { 'name' => 'parcela', 'type' => 'boolean', 'required' => false,
          'description' => 'true quando ele quer saber de parcela, do vencimento dela, de como paga ou de boleto, ou está cobrando essa ' \
                           'resposta. false para o resto.' },
        { 'name' => 'pdf', 'type' => 'string', 'required' => false, 'enum' => PDFS,
          'description' => '"mandar" quando ele pede a apólice, o PDF ou o documento do seguro. "mandar_de_novo" só quando ele diz que o ' \
                           'PDF não chegou ou pede outra vez depois de receber. null se ele não pediu.' }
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
    return resposta(:outro_canal) if delivery.na_ligacao? || !self.class.na_conversa?(conversa)

    cliente = ::Carteira::ClienteDoNumero.new(conversa.account, conversa.contact_inbox)
    resultado = confirmar(cliente)
    resultado == :confirmado ? seguros_do(cliente) : sem_os_seguros(ou_com_a_equipe(resultado, cliente))
  end

  private

  def conversa = delivery&.conversation

  # O Testar: responde como responderia ao cliente já reconhecido.
  def exemplo
    orientacao = "#{::Carteira::SeguroDeExemplo::TESTE}#{ORIENTACOES.fetch(:seguros)}"
    { situacao: :seguros, orientacao: orientacao, **::Carteira::SeguroDeExemplo.call(agent.account),
      pdf: (PDF_NO_TESTE if pediu_o_pdf?) }.compact.to_json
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

    seguros = para_o_agente(apolices)
    dele = { **seguros.call, **cliente.atencao(apolices) }
    return sem_os_seguros(dele.key?(:atencao) ? :a_conferir : :sem_seguro) if dele[:seguros].empty?

    dele.merge!(pdf_e_voltas(seguros))
    @reconhecido = cliente.documento ? :cpf : :ficha
    resposta(seguros.lendo.any? ? :lendo : :seguros, hoje: ::Carteira::Selo.hoje(conversa.account).iso8601, **dele, **assistencia)
  end

  # Quando pedir outro dado não resolve, a equipe confere. Vem depois da confirmação: o CPF pode achar o seguro noutra ficha.
  def ou_com_a_equipe(situacao, cliente)
    return situacao if %i[empresa muitas_tentativas].include?(situacao)

    cliente.so_com_a_equipe? ? :a_conferir : situacao
  end

  # No turno da volta não se promete outra.
  def para_o_agente(apolices)
    ::Carteira::SegurosParaOAgente.new(conversa.account, apolices, seguro: params['seguro'], placa: params['placa'],
                                                                   perguntou: perguntou,
                                                                   conversa: (conversa unless delivery.turno_de_evento?))
  end

  # O PDF que ele pediu e o que o agente volta para dizer.
  def pdf_e_voltas(seguros)
    pdf = o_pdf(seguros) if pediu_o_pdf?
    seguros.lendo.each { |assunto, apolice| voltar_com(apolice, assunto) }
    seguros.lidas.each { |assunto, apolice| ja_lida(apolice, assunto) }
    { pdf: pdf }.compact
  end

  def pediu_o_pdf? = params['pdf'].present?

  def perguntou
    [(LEITURAS::COBERTURA if params['cobertura'] == true), (LEITURAS::PARCELA if params['parcela'] == true),
     (LEITURAS::PDF if pediu_o_pdf?)].compact
  end

  # Marca o PDF para sair antes da resposta. -> o que o agente diz.
  def o_pdf(seguros)
    apolice = seguros.pdf
    return apolice if apolice.is_a?(String)

    de_novo = params['pdf'] == MANDAR_DE_NOVO
    return PDF_JA_FOI if !de_novo && EntregaDaApolice.enviada_ha_pouco?(conversa, apolice)

    delivery.marcar_cartao(EntregaDaApolice.cartao(apolice, de_novo: de_novo)) unless EntregaDaApolice.marcada?(delivery, apolice)
    ja_lida(apolice, LEITURAS::PDF)
    bem = ::Carteira::BemSemPlaca.new(apolice).texto
    format(PDF_VAI_JUNTO, bem: (" (#{bem})" if bem))
  end

  # Este turno tem a resposta: a volta que estava prometida não repete.
  def ja_lida(apolice, assunto)
    evento = ::Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice, assunto)
    return evento.entregue!(conversa, delivery.turno) if perguntou.include?(assunto) && !delivery.turno_de_evento?

    delivery.cobertura_em_maos! if delivery.turno == evento.marca && LEITURAS.serve?(apolice, assunto)
  end

  # A apólice está sendo lida: o agente volta sozinho com a resposta.
  #
  # Sem mensagem de origem (o turno da passagem), conta a última que o turno leu: quem da equipe escreveu antes não cala a volta, e quem
  # escreve enquanto a IA pensa, sim.
  def voltar_com(apolice, assunto)
    job = ::Autonomia::Agents::Operate::CoberturaLidaJob
    pedido = { 'agente' => agent.id, 'apolice' => apolice.id, 'pedida_em' => apolice.coberturas_pedidas_em.to_i, 'assunto' => assunto,
               'mensagem' => delivery.origin_message_id || delivery.janela.max }
    job.set(wait: job::ESPERA).perform_later(conversa.id, pedido)
    ::Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice, assunto).prometida!(conversa)
  end

  def sem_os_seguros(situacao) = resposta(situacao, **assistencia)

  # O telefone da assistência do carro da placa, saiba-se ou não quem é o cliente.
  def assistencia
    { assistencia: ::Carteira::AssistenciaPelaPlaca.new(conversa.account, params['placa'], conversa.contact_inbox).call }.compact
  end

  def resposta(situacao, **dados)
    anotar(situacao, dados) if conversa
    { situacao: situacao, orientacao: ORIENTACOES.fetch(situacao), **dados }.to_json
  end

  # assistencia: saiu algum telefone. reconhecido: pela ficha ou pelo CPF.
  def anotar(situacao, dados)
    ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:consulta_de_seguro, conversation_id: conversa.id, agent: agent.id,
                                                                                   situacao: situacao, reconhecido: @reconhecido,
                                                                                   assistencia: dados.dig(:assistencia, :telefones).present?)
  end
end
