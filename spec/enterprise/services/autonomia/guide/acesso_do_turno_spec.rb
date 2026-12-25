require 'rails_helper'

# Quem perdeu acesso não ouve de novo, pela memória do Guia, o que não pode mais ver (#4082, memória PR 3).
RSpec.describe Autonomia::Guide::AcessoDoTurno do
  let(:conta) { create(:account) }
  let(:pessoa) { create(:user, account: conta, role: :agent) }
  let(:account_user) { conta.account_users.find_by(user_id: pessoa.id) }
  let(:caixa) { create(:inbox, account: conta) }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: pessoa, titulo: 'teste') }

  def hoje = described_class.new(AccountUser.find(account_user.id))

  def com_funcao(*permissoes)
    account_user.update!(custom_role: CustomRole.create!(account: conta, name: SecureRandom.hex(4), permissions: permissoes))
  end

  def respondido(acesso: hoje.marca, aviso: nil)
    Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'quem escreveu?', tela: 'home').tap do |turno|
      turno.update!(status: 'done', resposta: 'A Ana escreveu.', diagnostico: { 'acesso' => acesso, 'aviso_id' => aviso }.compact)
    end
  end

  # A conversa relida do banco, com o acesso de agora.
  def lida = Autonomia::Guide::Conversa.find(conversa.id)
  def falas = lida.historico.pluck(:content)
  def na_tela = lida.para_tela['turnos'].pluck('resposta')

  it 'com o mesmo acesso, a resposta continua na memória e na tela', :aggregate_failures do
    create(:inbox_member, user: pessoa, inbox: caixa)
    respondido

    expect(falas).to eq(['quem escreveu?', 'A Ana escreveu.'])
    expect(na_tela).to eq(['A Ana escreveu.'])
  end

  it 'quem saiu da caixa não ouve mais a resposta, e ela sai da tela', :aggregate_failures do
    membro = create(:inbox_member, user: pessoa, inbox: caixa)
    respondido
    membro.destroy!

    expect(falas).to eq(['quem escreveu?'])
    expect(na_tela).to eq([])
  end

  it 'quem saiu do time também não' do
    membro = create(:team_member, user: pessoa, team: create(:team, account: conta))
    respondido
    membro.destroy!

    expect(falas).to eq(['quem escreveu?'])
  end

  it 'a caixa apagada da conta não some com a conversa' do
    create(:inbox_member, user: pessoa, inbox: caixa)
    respondido
    InboxMember.where(inbox_id: caixa.id).delete_all
    Inbox.where(id: caixa.id).delete_all

    expect(falas).to include('A Ana escreveu.')
  end

  it 'quem era administrador e deixou de ser perde o que viu como administrador', :aggregate_failures do
    account_user.update!(role: :administrator)
    respondido
    expect(falas).to include('A Ana escreveu.')

    account_user.update!(role: :agent)
    expect(falas).to eq(['quem escreveu?'])
  end

  it 'perder uma parte da função tira a resposta; ganhar outra não tira nada', :aggregate_failures do
    com_funcao('crm_view', 'report_manage')
    respondido

    com_funcao('crm_view', 'report_manage', 'contact_view')
    expect(falas).to include('A Ana escreveu.')

    com_funcao('crm_view')
    expect(falas).to eq(['quem escreveu?'])
  end

  it 'perder só o poder de mexer não esconde o que a pessoa ainda pode ler' do
    com_funcao('contact_manage', 'conversation_manage', 'crm_view', 'crm_export')
    respondido
    com_funcao('contact_view', 'conversation_view', 'crm_view')

    expect(falas).to include('A Ana escreveu.')
  end

  it 'passar a administrar o CRM inteiro não esconde o que a pessoa via antes' do
    com_funcao('crm_view', 'crm_view_reports')
    respondido
    com_funcao('crm_admin')

    expect(falas).to include('A Ana escreveu.')
  end

  it 'turno sem marca: fora da memória de quem não administra, e ainda na tela', :aggregate_failures do
    respondido(acesso: nil)
    expect(falas).to eq(['quem escreveu?'])
    expect(na_tela).to eq(['A Ana escreveu.'])

    account_user.update!(role: :administrator)
    expect(falas).to include('A Ana escreveu.')
  end

  it 'a mensagem mandada no meio do trabalho sai da tela junto com a resposta que a leu' do
    membro = create(:inbox_member, user: pessoa, inbox: caixa)
    principal = respondido
    junta = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'e ontem?', tela: 'home')
    Autonomia::Guide::Turno.juntar(junta.pedido_id, principal.pedido_id)
    membro.destroy!

    expect(na_tela).to eq([])
  end

  it 'o agente que ganha uma função que lê o mesmo não perde a conversa; com menos leitura, perde', :aggregate_failures do
    respondido
    com_funcao('conversation_manage', 'contact_view', 'crm_manage_cards', 'crm_view_reports', 'report_manage')
    expect(falas).to include('A Ana escreveu.')

    com_funcao('contact_view')
    expect(falas).to eq(['quem escreveu?'])
  end

  describe 'aviso do Guia' do
    def avisado(chave)
      aviso = Autonomia::Guide::Aviso.create!(account: conta, user: pessoa, chave: chave, gravidade: 'agir', texto: 'Olhe isto.')
      respondido(acesso: nil, aviso: aviso.id)
    end

    it 'o das integrações volta para quem ainda cuida delas', :aggregate_failures do
      avisado('email_parado:1:2:3')
      com_funcao('integration_manage')
      expect(falas.size).to eq(1)

      com_funcao('contact_view')
      expect(falas).to eq([])
    end

    it 'o resumo volta só para quem ainda receberia todos os que ele repete', :aggregate_failures do
      repetidos = ['email_parado:1:2:3', 'gasto:1:2:3:2026-12-24'].map do |chave|
        Autonomia::Guide::Aviso.create!(account: conta, user: pessoa, chave: chave, gravidade: 'agir', texto: 'Olhe isto.').id
      end
      resumo = Autonomia::Guide::Aviso.create!(account: conta, user: pessoa, chave: 'resumo:1:2026-12-25', gravidade: 'info', texto: 'Resumo.',
                                               sinal: { 'avisos' => repetidos })
      turno = Autonomia::Guide::Turno.do_aviso(conversa, resumo)
      ve = -> { described_class.de(conta, pessoa).then { |acesso| [acesso.recebe_aviso?(resumo.id), !acesso.esconde?(turno)] } }

      com_funcao('integration_manage', 'financial_view')
      expect(ve.call).to eq([true, true])
      com_funcao('integration_manage')
      expect(ve.call).to eq([false, false])
      com_funcao('financial_view')
      expect(ve.call).to eq([false, false])
    end

    it 'o que ela ainda pode ver não perde o lugar para os que ela não pode mais' do
      avisado('email_parado:1:2:3')
      3.times { |n| avisado("whatsapp_api:1:2:#{n}") }
      com_funcao('integration_manage')

      expect(falas.size).to eq(1)
    end

    it 'o que é só de administrador não volta para quem deixou de ser' do
      avisado('whatsapp_api:1:2:3')
      com_funcao('integration_manage')

      expect(falas).to eq([])
    end
  end
end
