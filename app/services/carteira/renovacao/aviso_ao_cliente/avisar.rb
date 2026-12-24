# O lembrete da renovação a um cliente (#4143), uma vez só por momento. O passo da história é gravado antes de a mensagem
# sair, com o cliente travado e a vez dele conferida de novo: duas passadas ao mesmo tempo não mandam duas mensagens. Depois,
# o passo ganha o id da mensagem.
#
# Se algo falhar entre o passo e a mensagem, o passo fica sem o id, e nada sai de novo até Conferir olhar a conversa e
# dizer se a mensagem saiu.
class Carteira::Renovacao::AvisoAoCliente::Avisar
  Aviso = Carteira::Renovacao::AvisoAoCliente

  def initialize(config, contact_id)
    @config = config
    @contact_id = contact_id
  end

  # -> a mensagem, ou nil quando não é a hora deste cliente.
  def call
    vez = a_vez
    return if vez.nil?

    contato = vez.apolices.first.contact
    envio = Aviso::Envio.new(@config, contato, vez)
    impedimento = envio.impedimento
    registrar(contato, vez, Aviso::NAO_SAIU) if impedimento == Aviso::Envio::SEM_WHATSAPP
    return if impedimento

    mandar(envio, registrar(contato, vez, Aviso::ENVIADO))
  end

  private

  def a_vez
    Aviso::Destinatarios.new(@config, contact_id: @contact_id).call.first
  end

  def mandar(envio, passos)
    return if passos.empty?

    envio.mandar(passos.map(&:id)).tap { |mensagem| passos.each { |passo| Aviso::Conferir.anotar(passo, mensagem) } }
  end

  # Os passos na história, um por seguro; nenhum quando a vez mudou.
  def registrar(contato, vez, tipo)
    contato.with_lock(requires_new: true) do
      next [] unless a_vez == vez

      vez.apolices.map do |apolice|
        apolice.eventos.create!(tipo: tipo, quando: Time.current,
                                valores: { marco: vez.marco, vigencia: apolice.fim_vigencia.iso8601 })
      end
    end
  end
end
