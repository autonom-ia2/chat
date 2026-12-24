# O lembrete da renovação ao cliente (#4143): o que os specs dele repetem. Tudo fictício; a Meta e o conector são falsos.
module CarteiraAvisoHelpers
  # O WhatsApp conectado pelo celular.
  def caixa_do_celular(conta, sessao: '5511900001111')
    create(:channel_api, account: conta, additional_attributes: { 'provider' => 'waha', 'session' => sessao }).inbox
  end

  def ligar_lembrete(conta, caixa:)
    create(:carteira_renovacao_config, account: conta, aviso_inbox: caixa, aviso_ligado_em: 60.days.ago)
  end

  def autorizar_custo(conta, marca: 'utility')
    WhatsappTemplateConsent.create!(account: conta, marca: marca, acao: WhatsappTemplateConsent::LIGOU, versao_aviso: 'v1', texto_aviso: 'Aviso.')
  end

  # Os modelos do lembrete na lista da caixa: { 30 => 'APPROVED', 15 => 'PENDING' }.
  def modelos_do_lembrete(caixa, situacoes, categoria: 'UTILITY')
    modelos = situacoes.map do |momento, situacao|
      Whatsapp::Templates::Finalidades.pronto('renovacao_aviso', momento: momento).corpo.deep_stringify_keys
                                      .merge('id' => "t-#{momento}", 'status' => situacao, 'category' => categoria)
    end
    caixa.channel.update_columns(message_templates: modelos) # rubocop:disable Rails/SkipsModelValidations
  end

  # Uma conversa do cliente na caixa, com a última mensagem dele em `quando`. No oficial, `numero` é o do WhatsApp dele.
  def conversa_com(contato, caixa, quando:, numero: contato.phone_number)
    do_oficial = numero.delete_prefix('+') if caixa.channel.is_a?(Channel::Whatsapp)
    vinculo = create(:contact_inbox, contact: contato, inbox: caixa, source_id: do_oficial)
    conversa = create(:conversation, account: contato.account, inbox: caixa, contact: contato, contact_inbox: vinculo, status: :open)
    mensagem_do_cliente(conversa, quando: quando)
    conversa
  end

  def mensagem_do_cliente(conversa, quando: Time.current)
    create(:message, account: conversa.account, inbox: conversa.inbox, conversation: conversa, sender: conversa.contact,
                     message_type: :incoming, created_at: quando)
  end

  def lembretes_de(apolice)
    apolice.eventos.reload.where(tipo: %w[aviso_renovacao_enviado aviso_nao_saiu]).order(:quando, :id)
  end
end

RSpec.configure do |config|
  config.include CarteiraAvisoHelpers
end
