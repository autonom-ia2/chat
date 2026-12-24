# O CARTÃO "ANTES DA FALA" (#3273, T11): o PDF da cotação de auto (`SeguroAuto::EntregaDaCotacao`) sai ANTES da resposta
# do turno (aceite do produto: "o PDF, seguido das opções"), e não depois da âncora como os outros cartões
# (`CartoesDoTurno`). Só os cartões com `posicao: 'antes'` passam por aqui (`antes`); nenhum outro cartão tem essa chave.
#
# A ORDEM É A DO CANAL, NÃO A DO BANCO (T11 correção 1): a mensagem com anexo vai ao canal com 2 s de espera
# (`Message#send_reply`) e a de texto na hora, então postar o PDF antes do texto não basta. Como a interação depois do
# áudio (#1479, `EnviarCartoesJob`), a resposta espera o PDF sair (`SaidaDaMensagem`):
#   - o turno com cartão `antes` vai sempre pela entrega em pedaços (`Responder#deliver`), que já é encadeada por job;
#     as REFERÊNCIAS dos cartões (tipo, chave, token; os argumentos do job vão ao log) vão no meta da cadeia (`no_meta`);
#   - o pedaço 0 posta o PDF sob o lock da conversa, depois das guardas do pedaço (`postar!`), e só posta o texto quando o
#     PDF saiu (`saida`): pendente, o pedaço 0 se reagenda em ESPERA, até o TETO contado do PDF; falhou ou passou do
#     TETO, a resposta sai assim mesmo, com `fala_degradada` (o texto nunca se perde).
#   - fora dos pedaços (o turno da passagem, `ResponderAPassagem`, que é o 1º turno quando a conversa chega ao agente; os
#     turnos de evento, `ResponderAoEvento` e `ResponderAoEventoDaViagem`; e a resposta sem pedaço nenhum), a mesma
#     garantia no próprio turno (T11 correção 2, `Responder#pdf_antes_no_canal`): o PDF sai sob o lock, com as guardas da
#     hora de postar, e o turno espera aqui (`esperar_no_turno`), lendo só o estado do canal, até o PDF sair, falhar ou
#     passar do TETO_NO_TURNO (20 s), como a `ConsultaNoTurno` espera a consulta: abaixo dos 25 s do desligamento do
#     Sidekiq, e sem segurar a thread enquanto ela atrasa o próprio envio do PDF (T11 correção 3). Antes de cada pausa
#     a conexão volta ao pool (`ConexaoDoBanco.soltar`). Só então o texto sai, sob o lock e com as guardas de novo, pelo
#     `post_reply!` de cada classe (a chave da passagem, a marca do evento: nada muda nelas).
#     LIMITE ACEITO (T11 correção 3, registrar no PR): o turno de evento não reconhece turno superado; o texto do evento
#     pode sair depois do texto de um turno novo do cliente. A corrida já existia; a espera pelo PDF alarga a janela.
#   - o PDF que virou nota privada (há responsável na conversa) não vai ao canal: conta como saído e não segura o texto.
# Sem cartão `antes` (só o PDF da cotação de auto, a minuta da garantia e a apólice do cliente, #4146), nada disto roda: nem consulta.
#
# QUANDO: só quando a resposta vai sair. O turno superado, o silêncio ou a pessoa que respondeu param antes, e o cartão
# não sai (`cartao_descartado`).
#
# UMA VEZ SÓ: cada mensagem leva o token do cartão (`autonomia_cartao_token`, o mesmo formato do `CartoesDoTurno`), e o
# cartão já postado não sai de novo (`postada?`), no retry do turno ou do pedaço. Cartão que não pode sair (a cotação
# sumiu, outro plano foi gravado depois, o PDF sumiu) é descartado com `cartao_descartado`. Erro ao postar não impede a
# resposta: cada cartão roda num savepoint (o erro de banco não envenena a transação da resposta), e o erro fica no log
# com ids e a classe e em `cartao_nao_enviado` motivo=erro_ao_postar.
class Autonomia::Agents::Operate::CartoesAntesDaFala
  CartoesDoTurno = ::Autonomia::Agents::Operate::CartoesDoTurno
  # As entregas dos cartões `antes`, pelo tipo. Cartão `antes` de outro tipo é descartado (`tipo_desconhecido`).
  ENTREGAS = [::Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao,
              ::Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta,
              ::Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice].freeze
  DA_APOLICE = ::Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
  ANTES = 'antes'.freeze
  # A chave do meta da cadeia de pedaços com as referências dos cartões `antes`, e a marca de que já foram postados
  # (o pedaço 0 reagendado só espera o canal).
  NO_META = 'autonomia_cartoes_antes'.freeze
  POSTADOS = 'autonomia_cartoes_antes_postados'.freeze
  # A espera do pedaço 0 pelo PDF: as mesmas da interação depois do áudio.
  ESPERA = ::Autonomia::Agents::Operate::EnviarCartoesJob::ESPERA
  TETO = ::Autonomia::Agents::Operate::EnviarCartoesJob::TETO
  # A espera dentro do turno (fora da cadeia): uma leitura do canal por segundo, com teto próprio, menor que o da cadeia
  # (abaixo dos 25 s do desligamento do Sidekiq; a thread presa atrasa o próprio SendReplyJob do PDF).
  TETO_NO_TURNO = 20.seconds
  PAUSA_NO_TURNO = 1
  VOLTAS_NO_TURNO = (TETO_NO_TURNO.to_i / PAUSA_NO_TURNO) + 1
  FALHAS_AO_POSTAR = [ActiveRecord::ActiveRecordError].freeze

  class << self
    def antes?(cartao) = cartao.to_h['posicao'] == ANTES

    # Só os cartões `antes` do turno, com o mesmo token da âncora. [] sem eles: quem chama não faz mais nada.
    def antes(delivery)
      Array(delivery&.cartoes).select { |cartao| antes?(cartao) }.map do |cartao|
        cartao.slice(*CartoesDoTurno::CAMPOS, 'posicao').merge('token' => CartoesDoTurno.token(delivery.turno, cartao))
      end
    end

    # O meta da cadeia com as referências dos cartões. {} sem cartão: o meta de sempre.
    def no_meta(cartoes)
      return {} if cartoes.empty?

      { NO_META => cartoes.map { |cartao| cartao.slice(*CartoesDoTurno::REFERENCIA) } }
    end

    # As referências dos cartões `antes` no meta da cadeia. [] sem elas.
    def do_meta(meta)
      Array(meta.to_h[NO_META]).select { |cartao| cartao.is_a?(Hash) && cartao['token'].present? }
    end

    # Posta cada cartão, na ordem. Quem chama tem o lock da conversa e só chama com cartão (`cartoes.any?`). -> nil.
    def postar!(conversation:, cartoes:, sender_id:, agent_id:, msg:)
      postador = new(conversation: conversation, sender_id: sender_id, agent_id: agent_id, msg: msg)
      cartoes.each { |cartao| postador.postar_um!(cartao) }
      nil
    end

    # A resposta pode sair? Pelos PDFs já postados destes cartões (`SaidaDaMensagem`): -> :pode (todos saíram, ou nenhum
    # foi postado), :esperar (algum pendente, dentro do TETO contado dele) ou o motivo da degradação, e a resposta sai
    # assim mesmo (:anterior_falhou, :anterior_pendente). `teto`: o da cadeia (TETO) ou o do turno (TETO_NO_TURNO).
    def saida(conversation, cartoes, teto: TETO)
      pdfs = cartoes.filter_map { |cartao| mensagem(conversation, cartao['token']) }
      estados = pdfs.group_by { |pdf| estado_do_pdf(pdf) }
      return :anterior_falhou if estados.key?(:falhou)
      return :pode unless estados.key?(:pendente)

      estados[:pendente].map(&:created_at).min > teto.ago ? :esperar : :anterior_pendente
    end

    # A nota privada (há responsável na conversa) não vai ao canal: conta como saída e não segura o texto. Só aqui: a
    # `SaidaDaMensagem` segue igual para os outros usos. A nota do PDF que saiu no WhatsApp do segurado (#4147) espera por ele lá.
    def estado_do_pdf(pdf)
      pdf = DA_APOLICE.que_levou(pdf)
      pdf.private? ? :saiu : ::Autonomia::Agents::Operate::SaidaDaMensagem.estado(pdf)
    end

    # Fora da cadeia: o turno espera o PDF postado sair para o canal, lendo `saida` a cada PAUSA_NO_TURNO, sem lock e sem
    # conexão presa na pausa (`ConexaoDoBanco.soltar`, como a `ConsultaNoTurno`). Falhou ou passou do TETO_NO_TURNO:
    # `fala_degradada`, e o texto sai assim mesmo. -> nil.
    def esperar_no_turno(conversation, cartoes, agent_id:, msg:)
      VOLTAS_NO_TURNO.times do
        saida = saida(conversation, cartoes, teto: TETO_NO_TURNO)
        return if saida == :pode
        return degradada(conversation, cartoes, agent_id: agent_id, msg: msg, motivo: saida) unless saida == :esperar

        ::Autonomia::Agents::Tools::ConexaoDoBanco.soltar
        pausar(PAUSA_NO_TURNO)
      end
      degradada(conversation, cartoes, agent_id: agent_id, msg: msg, motivo: :anterior_pendente)
    end

    # A fala sai sem o PDF no canal. -> nil.
    def degradada(conversation, cartoes, agent_id:, msg:, motivo:)
      ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:fala_degradada, conversation_id: conversation.id, agent: agent_id,
                                                                                 msg: msg, motivo: motivo)
      recusados = motivo == :anterior_falhou ? cartoes.select { |cartao| DA_APOLICE.que_levou(mensagem(conversation, cartao['token']))&.failed? } : []
      recusados.each { |cartao| mandar_depois(conversation, cartao, agent_id: agent_id, msg: msg) }
      nil
    end

    # A resposta diz que o PDF da apólice foi (#4146): no turno do cliente, o agente volta com ele. O turno de evento, que não tem
    # mensagem do cliente, tenta de novo sozinho.
    def mandar_depois(conversation, cartao, agent_id:, msg:)
      DA_APOLICE.mandar_depois(cartao, conversation, agente: agent_id, mensagem: msg) if msg && DA_APOLICE.cartao?(cartao)
    end

    # A pausa entre duas leituras, num método próprio para o spec dublar (como `ConsultaNoTurno.pausar`).
    def pausar(segundos)
      sleep(segundos)
    end

    def postada?(conversation, token)
      mensagem(conversation, token).present?
    end

    # Não foi postado, ou o canal o recusou.
    def faltou?(conversation, token)
      pdf = DA_APOLICE.que_levou(mensagem(conversation, token))
      pdf.nil? || pdf.failed?
    end

    # A mensagem deste cartão na conversa, ou nil. O `LIKE` é a peneira (`content_attributes` em produção é JSON dentro
    # de texto, e `->>` não o lê); quem decide é o atributo, como em `CartoesDoTurno#postada`.
    def mensagem(conversation, token)
      conversation.messages.outgoing.where(sender_type: 'AgentBot')
                  .where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(token.to_s)}%")
                  .reorder(id: :desc)
                  .find { |message| message.content_attributes.to_h[CartoesDoTurno::TOKEN].to_s == token.to_s }
    end
  end

  def initialize(conversation:, sender_id:, agent_id:, msg:)
    @conversation = conversation
    @sender_id = sender_id
    @agent_id = agent_id
    @msg = msg
  end

  def postar_um!(cartao)
    motivo = @conversation.transaction(requires_new: true) { motivo_ou_postar!(cartao) }
    return if motivo.nil?

    descartar(motivo)
    mandar_depois(cartao) unless motivo == 'ja_saiu'
  rescue *FALHAS_AO_POSTAR => e
    nao_enviado(e)
    mandar_depois(cartao)
  end

  private

  # -> nil quando postou (ou o cartão já tinha saído); senão o motivo de não postar. Num método próprio: o `return`
  # daqui não sai do bloco da transação.
  def motivo_ou_postar!(cartao)
    entrega = ENTREGAS.find { |classe| classe.cartao?(cartao) }
    return 'tipo_desconhecido' if entrega.nil?
    return if self.class.postada?(@conversation, cartao['token']) && !recusada_no_evento?(cartao)

    motivo = entrega.motivo_para_nao_postar(cartao, @conversation)
    return motivo if motivo

    entrega.new(conversation: @conversation, cotacao: entrega.cotacao_do(cartao, @conversation), sender_id: @sender_id,
                atributos: { 'autonomia_agent_id' => @agent_id, CartoesDoTurno::TOKEN => cartao['token'] }).postar!
    nil
  end

  # A apólice que o canal recusou sai de novo na nova tentativa do turno de evento, que tem o mesmo token (#4146).
  def recusada_no_evento?(cartao)
    @msg.nil? && DA_APOLICE.cartao?(cartao) && self.class.faltou?(@conversation, cartao['token'])
  end

  def mandar_depois(cartao) = self.class.mandar_depois(@conversation, cartao, agent_id: @agent_id, msg: @msg)

  def descartar(motivo)
    CartoesDoTurno.descartados(conversation_id: @conversation.id, agent: @agent_id, msg: @msg, motivo: motivo)
  end

  def nao_enviado(erro)
    Rails.logger.warn("[autonomia][operate] cartao_antes_nao_enviado conv=#{@conversation.id} msg=#{@msg} #{erro.class.name}")
    ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:cartao_nao_enviado, conversation_id: @conversation.id, msg: @msg,
                                                                                   motivo: 'erro_ao_postar')
  end
end
