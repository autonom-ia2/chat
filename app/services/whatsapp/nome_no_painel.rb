# #4260 — a conversa abriu: acerta o nome quando é seguro e diz o que a tela mostra. `sugestao` é o nome do WhatsApp para
# "Usar este nome"; `anterior`, o que o "Desfazer" devolve. A tela nunca mostra erro nem espera por vaga no motor.
#
# O motor só é consultado pelo contato que ainda não tem resposta guardada (Waha::NomeNaAgenda::GUARDA) e cujo nome ninguém
# escreveu no painel. Só a resposta de agora troca o nome: a guardada já foi usada quando chegou, e serve para mostrar. Os
# outros celulares não são consultados daqui; sem a resposta guardada deles, fica a sugestão, e a próxima mensagem do cliente
# confere todos (Waha::NomeDoContato).
class Whatsapp::NomeNoPainel
  def initialize(contact:, inbox:)
    @contact = contact
    @inbox = inbox
  end

  def perform
    agora = celular.consultar_para_o_painel if consultar?
    acertar(agora) if agora || !celular&.sessao
    { sugestao: nome_certo(agora || guardada).sugestao, anterior: Whatsapp::NomeTrocado.a_desfazer(@contact) }
  end

  private

  def consultar?
    celular&.sessao.present? && !Whatsapp::NomeTrocado.escrito?(@contact) && celular.guardada.nil?
  end

  # Sem celular (caixa oficial), vale o último nome de perfil que o WhatsApp mostrou.
  def acertar(leitura)
    if Waha::NomeAutomatico.automatico?(@contact.name, @contact)
      Waha::NomeDoContato.new(contact: @contact, inbox: @inbox).trocar(leitura) if leitura && @inbox.channel.try(:waha_provider?)
    else
      nome_certo(leitura).aplicar
    end
  end

  def nome_certo(leitura)
    Whatsapp::NomeCerto.new(@contact, leitura: leitura, outras: -> { outras })
  end

  # O perfil pode ter mudado depois da resposta guardada: o registrado no contato é o mais novo.
  def guardada
    celular&.guardada&.tap { |lida| lida.perfil = @contact.additional_attributes.to_h[Whatsapp::PerfilDoContato::NOME] || lida.perfil }
  end

  def celular
    @celular ||= Waha::NomeNaAgenda.new(contact: @contact, inbox: @inbox) if @inbox
  end

  def outras
    Waha::NomeNaAgenda.outras(@contact, @inbox) { |outro| outro.guardada || false }
  end
end
