# #4260 — a conversa abriu o painel do contato: acerta o nome quando é seguro e diz o que a tela mostra. `sugestao` é o nome
# do WhatsApp para "Usar este nome"; `anterior`, o que o "Desfazer" devolve. Sem celular, ou se ele não responder, vale o
# último nome de perfil guardado: a tela nunca mostra erro.
class Whatsapp::NomeNoPainel
  # Mais celulares que isto para conferir numa abertura de tela: fica a sugestão, e a próxima mensagem confere todos.
  MAX_CAIXAS = 5

  def initialize(contact:, inbox:)
    @contact = contact
    @inbox = inbox
  end

  def perform
    if Waha::NomeAutomatico.automatico?(@contact.name, @contact)
      Waha::NomeDoContato.new(contact: @contact, inbox: @inbox).trocar(leitura) if leitura && @inbox.channel.try(:waha_provider?)
    else
      nome_certo.aplicar
    end
    { sugestao: nome_certo.sugestao, anterior: Whatsapp::NomeTrocado.a_desfazer(@contact) }
  end

  private

  def nome_certo
    @nome_certo ||= Whatsapp::NomeCerto.new(@contact, leitura: leitura, sem_resposta: leitura.nil? && celular&.sessao.present?, outras: -> { outras })
  end

  def leitura
    return @leitura if defined?(@leitura)

    @leitura = celular&.ler_para_o_painel
  end

  def celular
    @celular ||= Waha::NomeNaAgenda.new(contact: @contact, inbox: @inbox) if @inbox
  end

  def outras
    caixas = Waha::NomeNaAgenda.caixas(@contact) - [@inbox]
    return [nil] if caixas.size > MAX_CAIXAS

    # Um celular sem resposta já é dúvida: não espera os seguintes.
    caixas.each_with_object([]) do |caixa, leituras|
      leituras << Waha::NomeNaAgenda.new(contact: @contact, inbox: caixa).ler_para_o_painel
      break leituras if leituras.last.nil?
    end
  end
end
