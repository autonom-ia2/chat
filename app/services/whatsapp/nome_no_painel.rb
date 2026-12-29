# #4260 — a conversa abriu: acerta o nome quando é seguro e diz o que a tela mostra. `sugestao` é o nome do WhatsApp para
# "Usar este nome"; `anterior`, o que o "Desfazer" devolve. A tela nunca mostra erro nem espera por vaga no motor.
#
# O motor só é consultado pelo contato que ainda não tem resposta guardada (Waha::NomeNaAgenda::GUARDA) e cujo nome ninguém
# escreveu no painel. Só a resposta de agora troca o nome: a guardada já foi usada quando chegou, e serve para mostrar, menos a
# de agenda vazia, em que quem decide é o nome do perfil, que pode ter chegado depois pela caixa oficial. Os
# outros celulares não são consultados daqui; sem a resposta guardada deles, fica a sugestão, e a próxima mensagem do cliente
# confere todos (Waha::NomeDoContato).
#
# A conversa de site, e-mail, Instagram ou da caixa oficial segue a mesma regra, com o celular em que o contato já conversou.
# Sem nenhum, só a oficial troca sozinha, pelo último nome de perfil que o WhatsApp mostrou.
class Whatsapp::NomeNoPainel
  def initialize(contact:, inbox:)
    @contact = contact
    @inbox = Waha::NomeNaAgenda.caixa_do_celular(contact, inbox) || inbox
  end

  def perform
    agora = celular.consultar_para_o_painel if consultar?
    leitura = agora || guardada
    acertar(leitura) if agora || oficial_sem_celular? || (leitura && leitura.agenda.blank?)
    { sugestao: nome_certo(leitura).sugestao, anterior: Whatsapp::NomeTrocado.a_desfazer(@contact) }
  end

  private

  def consultar?
    celular&.sessao.present? && !Whatsapp::NomeTrocado.escrito?(@contact) && celular.guardada.nil?
  end

  def oficial_sem_celular?
    @inbox&.channel.is_a?(Channel::Whatsapp) && !celular.sessao
  end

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
