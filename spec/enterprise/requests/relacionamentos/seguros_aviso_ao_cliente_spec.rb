require 'rails_helper'

# #4143: quem liga o lembrete sem a chave do financeiro não pode aceitar o custo da Meta. O pedido vai para o sino de quem
# pode. Depende da função personalizada (Enterprise). Tudo fictício.
RSpec.describe 'Carteira de seguros: pedir a autorização do lembrete', type: :request do
  let(:account) { conta_com_carteira(locale: 'pt_BR') }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:caminho) { "/api/v1/accounts/#{account.id}/relacionamentos/seguros/renovacoes" }

  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  before do
    account.enable_features!('whatsapp_templates_journey')
    caixa_oficial(account)
  end

  def pessoa_com(permissions)
    user = create(:user, account: account, role: :agent)
    role = CustomRole.create!(account: account, name: "Cargo #{SecureRandom.hex(4)}", permissions: permissions)
    AccountUser.find_by(account: account, user: user).update!(custom_role: role)
    user
  end

  def ligar(quem)
    put caminho, params: { avisarCliente: true }, headers: quem.create_new_auth_token, as: :json
    response.parsed_body['aviso']
  end

  it 'liga, avisa que falta e pede a quem pode, sem repetir o aviso no sino' do
    monta = pessoa_com(%w[contact_manage crm_view crm_manage_pipelines])
    pessoa_com(%w[financial_manage])

    perform_enqueued_jobs(only: Notification::RemoveDuplicateNotificationJob) do
      expect(ligar(monta)).to include('ligado' => true, 'autorizacao' => hash_including('pode' => false, 'pedida' => true))
      ligar(monta)
    end

    pedido = Notification.where(notification_type: 'carteira_renovacao').sole
    expect(pedido.user).to eq(admin)
    expect(I18n.with_locale(:pt_BR) { [pedido.push_message_title, pedido.push_message_body] })
      .to eq(['Falta a sua autorização', 'Autorize o custo do WhatsApp para o lembrete da renovação chegar aos clientes'])
  end

  it 'atendido, o pedido sai do sino, e dá para pedir de novo se a autorização for desligada' do
    monta = pessoa_com(%w[contact_manage crm_view crm_manage_pipelines])
    ligar(monta)
    autorizar_custo(account)
    Carteira::Renovacao::AvisosDaContaJob.perform_now(account.id)
    no_sino = Notification.count
    WhatsappTemplateConsent.create!(account: account, marca: 'utility', acao: WhatsappTemplateConsent::DESLIGOU, versao_aviso: 'v1',
                                    texto_aviso: 'Aviso.')
    get caminho, headers: monta.create_new_auth_token

    expect([no_sino, response.parsed_body['aviso']['autorizacao']['pedida']]).to eq([0, false])
  end

  it 'com o custo já autorizado, não pede nada' do
    autorizar_custo(account)

    expect { ligar(pessoa_com(%w[contact_manage crm_view crm_manage_pipelines])) }.not_to change(Notification, :count)
    expect(response.parsed_body['aviso']['autorizacao']).to be_nil
  end
end
