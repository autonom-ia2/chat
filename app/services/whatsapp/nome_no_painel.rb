# #4260 — a conversa abriu o painel do contato: acerta o nome quando é seguro e diz o que a tela mostra. `sugestao` é o nome
# do WhatsApp para "Usar este nome"; `anterior`, o que o "Desfazer" devolve. Sem celular, ou se ele não responder, vale o
# último nome de perfil guardado: a tela nunca mostra erro.
class Whatsapp::NomeNoPainel
  # Passado isto, nenhum outro celular é consultado nesta abertura: fica a sugestão, e a próxima mensagem confere todos.
  PRAZO = 4.seconds

  def initialize(contact:, inbox:)
    @contact = contact
    @inbox = inbox
  end

  def perform
    @limite = PRAZO.from_now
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
    Waha::NomeNaAgenda.outras(@contact, @inbox) { |celular| Time.current.before?(@limite) && celular.ler_para_o_painel }
  end
end
