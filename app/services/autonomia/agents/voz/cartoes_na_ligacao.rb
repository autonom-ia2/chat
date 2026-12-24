# O QUE A FERRAMENTA MARCOU PARA SAIR POR ESCRITO, NA LIGAÇÃO (#3759). No texto, a ferramenta não posta nada: marca o
# cartão no turno (`Delivery#marcar_cartao` e `trocar_cartao`: o PDF da cotação, o voucher, o mapa, o contato), e quem o
# posta é a resposta escrita, depois dela (`Operate::CartoesDoTurno`, `Operate::CartoesAntesDaFala`). Na ligação não há
# resposta escrita: o cartão ficava no turno e nunca saía, e a agente dizia "te mandei o comparativo no seu WhatsApp"
# (a ligação de teste de 12/12/2026). Aqui ele sai logo depois da ferramenta que o marcou, com a marca da ligação
# (`Ferramentas::MARCA_DO_ENVIO`): a Ponte acompanha a entrega (`EntregaNaLigacao`: ✓✓, "não saiu") e o turno de depois
# sabe que ele já foi (`DepoisDaLigacao#mandada_na_ligacao?`).
#
# A SAÍDA DA FERRAMENTA DIZ O QUE SAIU (`na_saida`): ganha `enviado_na_ligacao` ou `nao_enviado`, com o que a agente
# pode dizer, e perde o `pdf_vai_junto`, que no texto quer dizer "sai junto com a sua resposta". A agente só diz que
# mandou o que saiu. O PDF que virou nota privada (há responsável na conversa) não chegou ao cliente: conta como não
# enviado.
#
# Uma vez só por cartão: o token do turno da ligação (o formato do texto, `CartoesDoTurno.token`), conferido em memória e
# na conversa, sob o lock dela. As guardas de cada entrega são as do texto (a conta ligada, a cotação que ainda existe,
# a flag do mapa e do contato), sem as da âncora, que a ligação não tem. Erro ao postar não derruba a ferramenta: vira
# `nao_enviado`, com log de ids e a classe.
#
# O COMPARATIVO DE UMA COTAÇÃO JÁ CORRIGIDA NÃO SAI (#3848). No GPT-Live, o cliente que corrige um dado enquanto o
# backend cota faz a agente delegar de novo, e o backend responde uma delegação de cada vez: o comparativo da primeira
# cotação, com o dado errado, saía antes de a segunda começar. Com outra delegação na fila (`pedidos_na_fila`, da
# EsperaDoApoio), o comparativo pronto fica SEGURADO, e a saída diz à agente que ele sai em instantes, sem anunciar o
# envio: assim a fala não mente se ele sair. O próximo comparativo da ligação descarta o segurado só se a cotação dele
# corrige a anterior (`corrige_a_anterior`, quem diz é o modelo); outra viagem pedida junto não apaga a primeira, que sai
# antes dela. Sem outro comparativo, o segurado sai quando a fila esvazia, quando a agente desiste do backend ou no fim
# da ligação (`soltar_comparativo`). Com uma delegação só, nada muda: sai na hora.
class Autonomia::Agents::Voz::CartoesNaLigacao
  CartoesDoTurno = Autonomia::Agents::Operate::CartoesDoTurno
  NATIVO = CartoesDoTurno::NATIVO
  VOUCHER = CartoesDoTurno::VOUCHER
  COTACAO_AUTO = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  MINUTA = Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta
  APOLICE = Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
  # As entregas de PDF que postam com `new(...).postar!` (o voucher baixa o PDF fora do lock, `voucher!`).
  DE_PDF = [CartoesDoTurno::COMPARATIVO, COTACAO_AUTO, MINUTA, APOLICE].freeze
  O_QUE = { CartoesDoTurno::COMPARATIVO::TIPO_DO_CARTAO => 'o comparativo dos planos em PDF',
            VOUCHER::TIPO_DO_CARTAO => 'o voucher do seguro em PDF', COTACAO_AUTO::TIPO_DO_CARTAO => 'a cotação em PDF',
            MINUTA::TIPO_DO_CARTAO => 'a minuta em PDF', APOLICE::TIPO_DO_CARTAO => 'a apólice em PDF',
            'location' => 'a localização', 'contact' => 'o contato' }.freeze

  ENVIADO = 'Acabou de sair no WhatsApp do cliente, nesta conversa: %<o_que>s. Pode dizer, numa frase, que mandou ' \
            'por lá, sem pedir para ele abrir agora.'.freeze
  NAO_ENVIADO = 'Não saiu para o cliente: %<o_que>s. Não diga que mandou e não tente mandar de novo agora. Se você já ' \
                'tinha dito que ia mandar, diga numa frase simples, sem termo técnico e sem culpar o celular dele, algo ' \
                'como "não consegui te mandar agora". Fale o principal na ligação (o plano, o preço, a data). Se ele ' \
                'precisar ter isso na mão, diga que chega por aqui no WhatsApp depois da ligação e, ao encerrar, ponha no ' \
                'combinado que %<o_que>s precisa ir por escrito, marcando que depende da equipe.'.freeze
  SEGURADO = 'Sai em instantes no WhatsApp do cliente, junto com a próxima resposta: %<o_que>s. Não precisa anunciar o ' \
             'envio.'.freeze

  # A saída da ferramenta com o que saiu e o que não saiu (`postar`). O `pdf_vai_junto` sai sempre: na ligação não há
  # resposta escrita para o PDF ir junto (a ferramenta que marca de novo o mesmo cartão não ganha aviso novo). Sem
  # cartão nem essa chave, a saída como veio.
  def self.na_saida(saida, resultado)
    extra = avisos(resultado)
    dados = em_json(saida)
    return JSON.generate(dados.except('pdf_vai_junto').merge(extra)) if dados.is_a?(Hash) && (extra.any? || dados.key?('pdf_vai_junto'))

    extra.empty? ? saida : "#{saida}\n#{extra.values.join(' ')}"
  end

  def self.avisos(resultado)
    { 'enviado_na_ligacao' => [ENVIADO, resultado[:enviados]], 'nao_enviado' => [NAO_ENVIADO, resultado[:nao_enviados]],
      'segurado' => [SEGURADO, resultado[:segurados].to_a] }
      .select { |_chave, (_texto, cartoes)| cartoes.any? }
      .transform_values { |(texto, cartoes)| format(texto, o_que: cartoes.join(', ')) }
  end

  def self.em_json(saida)
    JSON.parse(saida.to_s)
  rescue JSON::ParserError
    nil
  end

  # `call`: nil fora de uma ligação (nada sai por aqui).
  def initialize(call:, agent:)
    @call = call
    @agent = agent
    @tratados = {}
    @trava = Mutex.new # as ferramentas rodam em threads da Ponte, às vezes duas ao mesmo tempo
    @pedidos_na_fila = 0
  end

  # Quantos pedidos da agente estão com o backend do GPT-Live (EsperaDoApoio). A Realtime não delega: fica 0. Sem a
  # trava: a Ponte não espera uma ferramenta que está postando.
  attr_writer :pedidos_na_fila

  # O comparativo segurado sai agora (a fila esvaziou sem outra cotação, a agente desistiu do backend, a ligação acabou).
  # Nunca levanta: quem chama é a Ponte ou o fim da ligação.
  def soltar_comparativo
    @trava.synchronize do
      next if @segurado.nil?

      cartao, sender_id = @segurado
      @segurado = nil
      @conversation = Conversation.find_by(id: @call.conversation_id)
      @tratados[cartao['token']] = saiu?(cartao, sender_id)
      Rails.logger.info("[voz] comparativo segurado saiu call=#{@call.id} saiu=#{@tratados[cartao['token']]}")
    end
  rescue StandardError => e
    Rails.logger.warn("[voz] comparativo segurado não saiu call=#{@call&.id} #{e.class.name}")
  end

  # Roda a ferramenta (o bloco) e posta o que ela marcou no turno da ligação (`Voz::Ferramentas#executar`). -> a saída
  # dela, com o que saiu. O que ela marcou: os cartões que não estavam no turno antes dela (cada marca é um hash novo).
  def depois_da_ferramenta(delivery, sender_id)
    return yield if @call.nil?

    antes = delivery.cartoes.map(&:object_id)
    saida = yield
    marcados = delivery.cartoes.reject { |cartao| antes.include?(cartao.object_id) }
    self.class.na_saida(saida, @trava.synchronize { postar(marcados, delivery.turno, sender_id) })
  end

  # Posta os cartões que ainda não saíram nesta ligação; o mesmo cartão marcado de novo diz o que aconteceu da primeira
  # vez, sem nova tentativa. A conversa é relida: o objeto da ligação é usado por outras threads da Ponte ao mesmo tempo.
  # -> { enviados: [o que saiu], nao_enviados: [o que não saiu] }
  def postar(marcados, turno, sender_id)
    @conversation = Conversation.find_by(id: @call.conversation_id)
    marcados.each_with_object({ enviados: [], nao_enviados: [], segurados: [] }) do |cartao, resultado|
      cartao = cartao.merge('token' => CartoesDoTurno.token(turno, cartao))
      o_que = O_QUE.fetch(cartao['tipo'], 'o material')
      next resultado[:segurados] << o_que if segurar?(cartao, sender_id)

      @tratados[cartao['token']] = saiu?(cartao, sender_id) unless @tratados.key?(cartao['token'])
      resultado[@tratados[cartao['token']] ? :enviados : :nao_enviados] << o_que
    end
  end

  private

  # Com outro pedido da agente na fila do backend, o comparativo fica segurado. O comparativo seguinte decide o que
  # acontece com o segurado: se a cotação dele corrige a anterior (`corrige_a_anterior`, quem diz é o modelo), o
  # segurado, com o dado errado, nunca sai; se é outra viagem, o segurado sai antes dele, e o cliente recebe os dois.
  def segurar?(cartao, sender_id)
    return false unless CartoesDoTurno::COMPARATIVO.cartao?(cartao)

    resolver_o_segurado(cartao) if @segurado
    return false unless @pedidos_na_fila.to_i > 1

    Rails.logger.info("[voz] comparativo segurado call=#{@call.id} na_fila=#{@pedidos_na_fila}")
    @segurado = [cartao, sender_id]
    true
  end

  def resolver_o_segurado(cartao)
    anterior, sender_id = @segurado
    @segurado = nil
    if corrige_a_anterior?(cartao)
      Rails.logger.info("[voz] comparativo segurado descartado call=#{@call.id}")
    else
      @tratados[anterior['token']] = saiu?(anterior, sender_id)
    end
  end

  def corrige_a_anterior?(cartao)
    CartoesDoTurno::COMPARATIVO.cotacao_do(cartao, @conversation)&.pedido.to_h['corrige_a_anterior'] == true
  end

  def saiu?(cartao, sender_id)
    return false if sender_id.nil? || @conversation.nil?

    atributos = { 'autonomia_agent_id' => @agent.id, CartoesDoTurno::TOKEN => cartao['token'],
                  Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO => @call.id }
    mensagem = if VOUCHER.cartao?(cartao)
                 voucher!(cartao, sender_id, atributos)
               else
                 @conversation.with_lock { criar!(cartao, sender_id, atributos) unless postada(cartao) }
                 postada(cartao)
               end
    mensagem.present? && !mensagem.private?
  rescue StandardError => e
    Rails.logger.warn("[voz] cartao_nao_enviado call=#{@call.id} conv=#{@call.conversation_id} tipo=#{cartao['tipo']} #{e.class.name}")
    false
  end

  def criar!(cartao, sender_id, atributos)
    entrega = DE_PDF.find { |classe| classe.cartao?(cartao) }
    return pdf!(entrega, cartao, sender_id, atributos) if entrega
    return if cartao['rich_message'].blank? || !NATIVO.ligado?(@conversation.account)

    CartoesDoTurno.mensagem_com_formato!(@conversation, cartao, sender_id: sender_id, atributos: atributos)
  end

  def pdf!(entrega, cartao, sender_id, atributos)
    return if impedido?(entrega, cartao)

    entrega.new(conversation: @conversation, cotacao: entrega.cotacao_do(cartao, @conversation), sender_id: sender_id,
                atributos: atributos).postar!
  end

  def impedido?(entrega, cartao)
    return true unless Autonomia::Agents::Config.enabled?(@conversation.account)
    return entrega.motivo_para_nao_postar(cartao, @conversation).present? if entrega.respond_to?(:motivo_para_nao_postar)

    entrega.cotacao_do(cartao, @conversation).nil?
  end

  def voucher!(cartao, sender_id, atributos)
    cotacao = VOUCHER.cotacao_do(cartao, @conversation)
    return if cotacao.nil? || !Autonomia::Agents::Config.enabled?(@conversation.account)

    VOUCHER.new(conversation: @conversation, cotacao: cotacao, sender_id: sender_id, atributos: atributos)
           .postar_com_guarda { VOUCHER::POSTADO if voucher_na_conversa(cotacao) }
    voucher_na_conversa(cotacao)
  end

  # O voucher desta cotação que já chegou ao cliente, por esta ligação ou por um turno escrito (o `EnviarCartoesJob`, com
  # outro token): ele não sai duas vezes, e a voz pode dizer que mandou. A nota da equipe não conta: o cliente não a viu.
  # O `LIKE` é a peneira; quem decide é o atributo.
  def voucher_na_conversa(cotacao)
    @conversation.messages.outgoing.where(sender_type: 'AgentBot', private: false)
                 .where('content_attributes::text LIKE ?', "%#{VOUCHER::CHAVE}%")
                 .find { |message| message.content_attributes.to_h[VOUCHER::CHAVE].to_s == cotacao.id.to_s }
  end

  def postada(cartao)
    Autonomia::Agents::Operate::CartoesAntesDaFala.mensagem(@conversation, cartao['token'])
  end
end
