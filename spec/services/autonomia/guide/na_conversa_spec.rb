require 'rails_helper'

# #4253 — "meu WhatsApp caiu": o servidor olha o estado, escolhe o caminho da pessoa e abre o cartão na conversa.
RSpec.describe Autonomia::Guide::NaConversa do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Ana Souza') }
  let(:numero) { '5511900000001' }
  let(:caixa) { caixa_waha(account) }
  let(:contexto) { contexto_de(admin) }

  def contexto_de(pessoa, **extra) = Autonomia::Guide::Contexto.new(account: account, user: pessoa, **extra)

  def reconectar(quem = contexto, **params)
    Autonomia::Agents::Tools::Native::GuiaReconectarWhatsapp.new(agent: nil, operador: quem, params: params.stringify_keys).call
  end

  def cair!
    caixa
    motor.mudar!(numero, 'STOPPED')
  end

  it 'é ferramenta só do Guia e não muda nada na conta', :aggregate_failures do
    ferramenta = Autonomia::Agents::Tools::Native::GuiaReconectarWhatsapp

    expect(Autonomia::Guide::Seed::FERRAMENTAS).to include(ferramenta.slug)
    expect(Autonomia::Agents::Tools::Registry::DO_GUIA).to include(ferramenta)
    expect(ferramenta.escreve?).to be(false)
  end

  it 'conectado: diz isso, sem cartão e sem mexer no WhatsApp', :aggregate_failures do
    caixa

    expect(reconectar).to include('Conectado agora')
    expect(contexto.na_conversa).to be_nil
    expect(motor.chamadas).not_to include(:logout_session, :restart_session, :start_session)
  end

  it 'caiu: abre o cartão com o caminho da pessoa, e quem pede o código é a tela', :aggregate_failures do
    cair!

    expect(reconectar).to include('Desconectado', 'O cartão')
    expect(contexto.na_conversa).to eq(
      'tipo' => 'whatsapp', 'caixas' => [{ 'id' => caixa.id, 'name' => caixa.name, 'waha_phone_number' => "+#{numero}", 'via' => 'gestor' }]
    )
    expect(motor.chamadas).not_to include(:logout_session, :restart_session, :start_session)
  end

  it 'só pede a data da queda quando ela existe', :aggregate_failures do
    cair!
    expect(reconectar).not_to include('desde')

    Waha::Conexao.aberta_da(caixa).update!(conectada_em: 3.days.ago, caiu_em: 1.hour.ago)
    expect(reconectar(contexto_de(admin))).to include('fora desde', 'desde quando')
  end

  it 'quem não pode reconectar ouve a quem pedir', :aggregate_failures do
    admin
    cair!
    de_fora = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: caixa, user: de_fora)
    quem = contexto_de(de_fora)

    expect(reconectar(quem)).to include('não pode reconectar', 'Ana Souza')
    expect(quem.na_conversa).to be_nil
  end

  it 'quem não vê a caixa não fica sabendo dela' do
    cair!

    expect(reconectar(contexto_de(create(:user, account: account, role: :agent)))).to include('não vê nenhum WhatsApp')
  end

  describe 'no lugar da ação que o modelo escolheu' do
    before { cair! }

    it 'qualquer uma das rotas abre o cartão pelo caminho da pessoa', :aggregate_failures do
      %w[waha_inboxes autonomia/invite_connection waha_member_connections].each do |base|
        quem = contexto_de(admin)
        texto = Autonomia::Agents::Tools::Native::GuiaExecucao.new(
          agent: nil, operador: quem,
          params: { 'acao' => "POST #{base}/:inbox_id/reconnect", 'caminho_json' => { inbox_id: caixa.id }.to_json }
        ).call

        expect(texto).to include('O cartão')
        expect(quem.na_conversa['caixas'].pluck('via')).to eq(['gestor'])
        expect(quem.execucao).to be_nil
      end
    end

    it 'as outras ações seguem o caminho delas' do
      expect(described_class.no_lugar_de('POST labels', {}, contexto)).to be_nil
    end
  end

  describe 'no turno' do
    let(:conversa) { Autonomia::Guide::Conversa.create!(account: account, user: admin) }
    let(:turno) { Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'meu whatsapp caiu', tela: nil) }

    before do
      cair!
      reconectar(contexto_de(admin, turno_id: turno.id))
    end

    it 'guarda só o id, e o cartão volta ao reabrir a conversa', :aggregate_failures do
      expect(turno.reload.diagnostico['na_conversa']).to eq('tipo' => 'whatsapp', 'ids' => [caixa.id])
      expect(turno.para_tela['na_conversa']['caixas'].first).to include('id' => caixa.id, 'via' => 'gestor')
    end

    it 'fica também quando a resposta falha' do
      Autonomia::Guide::Turno.falhar(turno.pedido_id, { 'erro' => 'X' })

      expect(turno.reload.na_conversa_para_tela).to be_present
    end

    it 'some para quem perdeu o acesso' do
      account.account_users.find_by(user: admin).update!(role: :agent)

      expect(turno.reload.na_conversa_para_tela).to be_nil
    end
  end
end
