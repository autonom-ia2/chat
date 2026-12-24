# Este número recebeu avisos nossos nas últimas 24 horas (#4010): é alguém da equipe, não um cliente. O aviso não vira conversa, então,
# quando a pessoa responde a ele, a mensagem chega como a de um contato qualquer. Com a marca, o agente sabe com quem fala
# (Autonomia::Agents::QuemFala) e a conversa não vira card sozinha (Crm::Relacao). Quem reconhece é o número que o WhatsApp entregou
# (NumeroDeQuemEscreve), nunca o telefone da ficha.
#
# Fica no Redis, por conta e número. O número vai embaralhado na chave, com o segredo da instalação, e o valor só leva o caso, a hora e os
# ids: o texto é montado na hora de ler (Aviso). Valem os últimos `NO_MAXIMO`, cada um por 24 horas, e dois avisos da mesma conversa contam
# como um, o mais novo, e também o resumo e o alerta dos Anúncios, que abrem a mesma tela. Redis fora do ar conta como
# "não é ela", e tudo segue como antes.
module Crm::AvisoNoWhatsapp::Marca
  DURA = 24.hours
  NO_MAXIMO = 5
  CHAVE = 'crm:aviso_no_whatsapp'.freeze
  FORA_DO_AR = [Redis::BaseError, ConnectionPool::TimeoutError].freeze

  module_function

  # dados: { 'caso' =>, 'conversation_id' =>, 'inbox_id' => } (Aviso).
  def gravar(account_id, phone, dados)
    chave = chave(account_id, phone)
    ::Redis::Alfred.with do |redis|
      redis.multi do |junto|
        junto.hset(chave, do_que(dados), dados.merge('em' => Time.current.to_f).to_json)
        junto.expire(chave, DURA.to_i)
      end
      podar(redis, chave)
    end
  rescue *FORA_DO_AR => e
    Rails.logger.warn("[aviso_no_whatsapp] sem_marca account=#{account_id} error=#{e.class}")
  end

  # -> os dados dos avisos que saíram para o número de quem escreve nesta conversa, do mais novo para o mais antigo. 'em': quando saiu.
  def de(conversation)
    numero = Crm::AvisoNoWhatsapp::NumeroDeQuemEscreve.de(conversation)
    return [] if numero.nil?

    os_ultimos(::Redis::Alfred.with { |redis| redis.hvals(chave(conversation.account_id, numero)) })
  rescue *FORA_DO_AR => e
    Rails.logger.warn("[aviso_no_whatsapp] sem_leitura account=#{conversation.account_id} error=#{e.class}")
    []
  end

  # Se outro aviso entra no meio, a poda fica para o próximo: apagar pelo que foi lido antes poderia levar o que acabou de sair.
  def podar(redis, chave)
    redis.watch(chave) do
      guardados = redis.hgetall(chave)
      sobram = guardados.keys - os_ultimos(guardados.values).map { |aviso| do_que(aviso) }
      sobram.any? ? redis.multi { |junto| junto.hdel(chave, sobram) } : redis.unwatch
    end
  end

  def os_ultimos(guardados)
    guardados.map { |guardado| JSON.parse(guardado) }.select { |aviso| aviso['em'] > DURA.ago.to_f }
             .max_by(NO_MAXIMO) { |aviso| aviso['em'] }
  end

  def do_que(dados)
    return "conversa:#{dados['conversation_id']}" if dados['conversation_id']
    return 'anuncios' if Crm::AvisoNoWhatsapp::Aviso::DOS_ANUNCIOS.include?(dados['caso'])

    dados.values_at('caso', 'inbox_id').compact.join(':')
  end

  def chave(account_id, phone)
    numero = "#{account_id}:#{Waha::Conexoes::Numero.comparavel(phone)}"
    "#{CHAVE}:#{OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, numero)}"
  end
end
