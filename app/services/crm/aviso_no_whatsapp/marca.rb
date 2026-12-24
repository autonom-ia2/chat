# Este número recebeu um aviso nosso nas últimas 24 horas (#4010): é alguém da equipe, não um cliente. O aviso não vira conversa, então,
# quando a pessoa responde a ele, a mensagem chega como a de um contato qualquer. Com a marca, o agente sabe com quem fala
# (Autonomia::Agents::QuemFala) e a conversa não vira card sozinha (Crm::Relacao). Quem reconhece é o número que o WhatsApp entregou
# (NumeroDeQuemEscreve), nunca o telefone da ficha.
#
# Fica no Redis, por conta e número. O número vai embaralhado na chave, com o segredo da instalação, e o valor só leva o caso e os ids: o
# texto é montado na hora de ler (Aviso). Vale o último aviso. Redis fora do ar conta como "não é ela", e tudo segue como antes.
module Crm::AvisoNoWhatsapp::Marca
  DURA = 24.hours
  CHAVE = 'crm:aviso_no_whatsapp'.freeze
  FORA_DO_AR = [Redis::BaseError, ConnectionPool::TimeoutError].freeze

  module_function

  # dados: { 'caso' =>, 'conversation_id' =>, 'inbox_id' => } (Aviso).
  def gravar(account_id, phone, dados)
    ::Redis::Alfred.setex(chave(account_id, phone), dados.to_json, DURA.to_i)
  rescue *FORA_DO_AR => e
    Rails.logger.warn("[aviso_no_whatsapp] sem_marca account=#{account_id} error=#{e.class}")
  end

  # -> os dados do último aviso que saiu para o número de quem escreve nesta conversa, ou nil.
  def de(conversation)
    numero = Crm::AvisoNoWhatsapp::NumeroDeQuemEscreve.de(conversation)
    return if numero.nil?

    guardado = ::Redis::Alfred.get(chave(conversation.account_id, numero))
    JSON.parse(guardado) if guardado
  rescue *FORA_DO_AR => e
    Rails.logger.warn("[aviso_no_whatsapp] sem_leitura account=#{conversation.account_id} error=#{e.class}")
    nil
  end

  def chave(account_id, phone)
    numero = "#{account_id}:#{Waha::Conexoes::Numero.comparavel(phone)}"
    "#{CHAVE}:#{OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, numero)}"
  end
end
