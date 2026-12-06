# Uma caixa do WhatsApp por QR Code que caiu e voltou, com um motor que sabe entregar o histórico e a trava de trazer
# conversas liberada (#3326). Números de exemplo.
RSpec.shared_context 'with caixa que voltou' do
  let(:account) { create(:account) }
  let(:dono) { create(:user, account: account, role: :administrator) }
  let(:motor) { 'https://waha.example/' }
  let(:canal) { caixa_do_motor(account, dono) }
  let(:caixa) { canal.inbox }
  let(:chat) { '5511900000010@c.us' }
  let(:agora) { Time.zone.parse('2026-12-03 15:00:00') }
  let(:caiu) { agora - 20.days }
  let(:voltou) { agora - 1.hour }
  let(:memoria) { ActiveSupport::Cache::MemoryStore.new }
  # O que o painel pediu ao conector.
  let(:pedidos) { [] }

  around { |example| with_modified_env(WAHA_RICH_NATIVE_ENGINES: motor) { example.run } }

  before do
    travel_to(agora)
    allow(Rails).to receive(:cache).and_return(memoria)
    allow(Waha::RichNative::MessageActionTrigger).to receive(:new) do |_url, pedido, *|
      pedidos << pedido
      instance_double(Waha::RichNative::MessageActionTrigger, execute: nil)
    end
    motor_declara('history_import' => true)
    queda(caixa, desde: caiu, ate: voltou)
  end

  def caixa_do_motor(conta, dono_do_token, sessao: '5511900000001')
    create(:channel_api, account: conta, webhook_url: "#{motor}webhooks/chatwoot/#{sessao}/app_#{sessao}",
                         additional_attributes: { 'provider' => 'waha', 'session' => sessao, 'app_id' => "app_#{sessao}",
                                                  'account_token_owner_user_id' => dono_do_token.id,
                                                  Waha::Trazidas::LIBERADA => true })
  end

  def motor_declara(autonomia)
    stub_request(:get, "#{motor}api/server/version")
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { autonomia: autonomia }.to_json)
    Waha::EngineCapabilities.refresh!(motor)
  end

  # O que o motor sabe fazer vale por 10 minutos, e o cron renova.
  def mais_tarde(quando)
    travel_to(quando)
    motor_declara('history_import' => true)
  end

  # Um período fechado (caiu e voltou) e o aberto, com a caixa conectada.
  def queda(inbox, desde:, ate:)
    comum = { account_id: inbox.account_id, inbox_id: inbox.id }
    Waha::Conexao.create!(**comum, conectada_em: desde, caiu_em: desde + 10.minutes, confirmada_em: desde + 20.minutes, voltou_em: ate)
    Waha::Conexao.abertas.find_or_create_by!(comum).update!(conectada_em: ate)
  end

  def trazida_em_andamento(inbox = caixa, **atributos)
    Waha::Trazida.create!(account_id: inbox.account_id, inbox: inbox, user: dono, situacao: :trazendo, periodo_inicio: caiu,
                          periodo_fim: voltou, comecar_em: voltou, comecou_em: agora, ultimo_sinal_em: agora, **atributos)
  end

  # Uma mensagem do histórico, como o conector a monta.
  def do_historico(codigo, hora:, nossa: false, texto: 'Oi, tudo bem?', quem: chat, **resto) # rubocop:disable Metrics/ParameterLists
    { 'id' => "#{nossa}_#{quem}_#{codigo}", 'sent_at' => hora.to_i, 'from_me' => nossa, 'status' => 'read', 'content' => texto,
      'contact' => { 'chat_id' => quem, 'jid' => quem.sub('@c.us', '@s.whatsapp.net'), 'phone_number' => "+#{quem.split('@').first}",
                     'name' => 'Cliente Exemplo' } }.merge(resto.deep_stringify_keys)
  end

  # Grava como a rota do conector grava: com o dono do token como usuário do pedido.
  def gravar(trazida, mensagem, arquivos: nil)
    Current.user = dono
    Waha::Trazidas::Gravar.new(trazida.reload, Waha::Trazidas::Pacote.new(mensagem, arquivos)).perform
  ensure
    Current.reset
  end

  # O conector terminou, e as conversas foram arrumadas.
  def terminar(trazida, desfecho = 'pronta')
    trazida.reload.encerrar!(desfecho)
    Waha::Trazidas::Arrumar.new(trazida.reload).perform
    trazida.reload
  end

  def contato_da_caixa(inbox = caixa, quem: chat)
    contato = create(:contact, account: inbox.account, name: 'Nome de Hoje', phone_number: "+#{quem.split('@').first}",
                               custom_attributes: { 'waha_whatsapp_chat_id' => quem })
    create(:contact_inbox, inbox: inbox, contact: contato)
    contato
  end

  def conversa_da_caixa(contato = contato_da_caixa, inbox: caixa, **atributos)
    create(:conversation, account: inbox.account, inbox: inbox, contact: contato,
                          contact_inbox: contato.contact_inboxes.find_by!(inbox_id: inbox.id), **atributos).reload
  end

  # Mensagem que entrou pelo caminho de sempre.
  def ao_vivo(conversa, tipo, hora:, **atributos)
    travel_to(hora) do
      sender = tipo == :incoming ? conversa.contact : dono
      conversa.messages.create!(account_id: conversa.account_id, inbox_id: conversa.inbox_id, message_type: tipo, content: 'Ao vivo',
                                sender: sender, **atributos)
    end
  end
end
