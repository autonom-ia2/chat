# #3677 — foto do contato na caixa WAHA. Antes, a foto vinha só na criação do contato (o conector manda o endereço) e nunca
# mais mudava: o número que trocou de dono ficava com o rosto do dono anterior. Agora a foto acompanha o perfil do WhatsApp,
# pela mesma busca da caixa híbrida (WhatsappHybrid::FotoDoContato), com os mesmos limites: por contato, 1 consulta a cada
# 7 dias (a mesma marca no Redis, que vale para o contato em qualquer caixa); por sessão, 1 a cada 15 s e 300 por dia; erro
# do motor pausa a sessão 1 hora. A diferença é a sessão: a da própria caixa WAHA, pelo motor dela.
# Gatilho: mensagem recebida do contato numa caixa WAHA, fora do histórico importado. Sem flag: a regra vale para todas as
# contas (decisão do Rodrigo, 11/12: automático).
class Waha::FotoDoContato < WhatsappHybrid::FotoDoContato
  # O que a busca usa da conexão da caixa híbrida.
  Sessao = Struct.new(:session_name, :inbox_id, keyword_init: true)

  def self.after_commit(message)
    return unless buscar_para?(message)

    Waha::FotoDoContatoJob.perform_later(message.sender_id, message.inbox_id)
  rescue StandardError => e
    Rails.logger.error("[waha] foto do contato (gatilho) #{e.class}")
  end

  def self.buscar_para?(message)
    message.incoming? && message.sender_type == 'Contact' && !message.content_attributes.to_h['history_import'] &&
      Waha::RichNative::Inbound.waha_inbox?(message) && !::Redis::Alfred.exists?(chave_do_contato(message.sender_id))
  end

  # A sessão gravada na caixa, sem pausa da busca de foto.
  def self.sessao_pronta?(sessao)
    sessao.session_name.present? && !::Redis::Alfred.exists?(chave_da_sessao(sessao.session_name))
  end

  private

  # O endereço que o próprio WhatsApp informou ao conector (com ou sem o nono dígito); sem ele, o telefone gravado.
  def contact_id
    jid || super
  end

  # A foto só sai quando a resposta vazia é confiável: perguntada pelo endereço que o WhatsApp informou, com a sessão
  # funcionando. Telefone sem o nono dígito certo ou sessão parada respondem "sem foto" para quem tem. A sessão só é
  # conferida quando há foto do WhatsApp a tirar (é uma consulta a mais ao motor).
  def pode_tirar_a_foto?
    jid.present? && Whatsapp::PerfilDoContato.foto_do_whatsapp?(@contact) &&
      @client.get_session(@connection.session_name, timeout: TIMEOUT).to_h['status'] == 'WORKING'
  end

  def jid
    Waha::ContactChatId.values(@contact, :jid).first
  end
end
