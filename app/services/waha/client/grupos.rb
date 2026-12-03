# Leitura de grupo pelo motor WAHA (#3329), incluído em Waha::Client.
# `max_retries: 0`: sem isso o Net::HTTP repete sozinho a leitura que estourou o prazo, e cada prazo vale o dobro.
module Waha::Client::Grupos
  # [{ 'id' => '…@lid' ou '…@c.us', 'pn' => '…@c.us' ou nil, 'role' => 'participant' }]. O motor não manda o nome.
  def group_participants(session:, group_id:, timeout: Waha::Client::DEFAULT_TIMEOUT)
    get("/api/#{session}/groups/#{URI.encode_www_form_component(group_id)}/participants/v2", timeout: timeout, max_retries: 0)
  end

  # A agenda inteira do aparelho: [{ 'id' => '…@c.us', 'name' => nome na agenda, 'pushname' => nome do perfil }].
  def contacts(session:, timeout: Waha::Client::DEFAULT_TIMEOUT)
    get("/api/contacts/all?#{URI.encode_www_form(session: session)}", timeout: timeout, max_retries: 0)
  end
end
