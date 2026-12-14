require 'rails_helper'

# #3606 C6 — a agente atendeu o cliente de uma pessoa da equipe: a dona recebe a nota com menção e o resumo.
describe Waha::Ligacoes::NotaParaADona do
  # A nota sai no idioma da conta.
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina').tap { |user| create(:inbox_member, user: user, inbox: inbox) } }
  let(:contato) { create(:contact, account: account, name: 'Carlos Pereira') }
  let(:conversation) { create(:conversation, inbox: inbox, account: account, contact: contato, assignee: marina) }
  let(:agent) { criar_principal(account, nome: 'Bia') }
  let(:resumo) { { 'estado' => 'pronto', 'quis' => 'Visitar o apartamento.', 'combinado' => 'Visita quinta às 10h.' } }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: contato, provider: :waha, provider_call_id: 'C1',
                  status: 'completed', duration_seconds: 185,
                  meta: { Waha::Ligacoes::Ia::Atendimento::MARCA => agent.id, Waha::Ligacoes::Resumo::CHAVE => resumo,
                          described_class::DONA => marina.id })
  end
  let(:notas) { conversation.messages.where(private: true) }

  it 'escreve uma nota privada que menciona a dona, com o resumo da ligação' do
    expect(described_class.escrever(call)).to be(true)

    nota = notas.last
    expect(nota.content).to include('Bia atendeu a ligação de Carlos Pereira (3 min).', 'O cliente quis: Visitar o apartamento.',
                                    'Combinado: Visita quinta às 10h.', "mention://user/#{marina.id}/")
    expect(nota.content_attributes).to include(described_class::MARCA => call.id)
  end

  it 'escreve uma vez só por ligação' do
    2.times { described_class.escrever(call.reload) }

    expect(notas.count).to eq(1)
  end

  it 'sem o resumo, avisa a dona do mesmo jeito' do
    call.update!(meta: call.meta.merge(Waha::Ligacoes::Resumo::CHAVE => { 'estado' => 'sem_credito' }))

    described_class.escrever(call)

    expect(notas.last.content).to include('O resumo não ficou pronto', "mention://user/#{marina.id}/")
  end

  it 'sem o resumo, o combinado que a agente registrou ao encerrar vai na nota' do
    call.update!(meta: call.meta.merge(Waha::Ligacoes::Resumo::CHAVE => { 'estado' => 'sem_credito' },
                                       Autonomia::Agents::Voz::Ferramentas::COMBINADO => 'Visita quinta às 10h.'))

    described_class.escrever(call)

    expect(notas.last.content).to include('Combinado: Visita quinta às 10h.', 'O resumo não ficou pronto')
  end

  it 'a ligação atendida antes da marca da dona: a dona vem da promessa do toque' do
    call.update!(meta: call.meta.except(described_class::DONA)
                           .merge(Waha::Ligacoes::Ia::Decisao::PROMESSA => { 'nome' => 'Bia', 'dona_id' => marina.id }))

    described_class.escrever(call.reload)

    expect(notas.last.content).to include("mention://user/#{marina.id}/")
  end

  it 'sem dona quando a agente atendeu, a dona da promessa não vale' do
    call.update!(meta: call.meta.merge(described_class::DONA => nil,
                                       Waha::Ligacoes::Ia::Decisao::PROMESSA => { 'nome' => 'Bia', 'dona_id' => marina.id }))

    expect(described_class.escrever(call.reload)).to be(false)
  end

  it 'a dona que saiu da caixa não recebe a nota (a equipe cuida)' do
    marina
    InboxMember.where(user: marina, inbox: inbox).destroy_all

    expect(described_class.escrever(call.reload)).to be(false)
    expect(notas).to be_empty
  end

  it 'nada sem dona no toque, nem na ligação que uma pessoa da equipe atendeu' do
    call.update!(meta: call.meta.except(described_class::DONA))
    expect(described_class.escrever(call.reload)).to be(false)

    call.update!(meta: call.meta.except(Waha::Ligacoes::Ia::Atendimento::MARCA))
    expect(described_class.escrever(call.reload)).to be(false)
    expect(notas).to be_empty
  end

  it 'a conversa passou para outra pessoa depois da ligação: a nota vai para a dona do toque' do
    ana = create(:user, account: account, role: :agent, name: 'Ana')
    conversation.update!(assignee: ana)

    described_class.escrever(call.reload)

    expect(notas.last.content).to include("mention://user/#{marina.id}/")
    expect(notas.last.content).not_to include("mention://user/#{ana.id}/")
  end

  it 'a garantia espera a ligação que ainda segue' do
    call.update!(status: 'in_progress')

    expect { Waha::Ligacoes::NotaParaADonaJob.perform_now(call.id) }.to have_enqueued_job(Waha::Ligacoes::NotaParaADonaJob).with(call.id, 1)
    expect(notas).to be_empty
  end

  it 'a garantia espera o resumo que ainda vem (sendo feito, ou a ligação acabou há pouco) em vez de dizer que ele não ficou pronto' do
    call.update!(meta: call.meta.merge(Waha::Ligacoes::Resumo::CHAVE => { 'estado' => 'fazendo', 'em' => Time.zone.now.to_i }))
    expect { Waha::Ligacoes::NotaParaADonaJob.perform_now(call.id) }.to have_enqueued_job(Waha::Ligacoes::NotaParaADonaJob).with(call.id, 1)

    call.update!(started_at: 4.minutes.ago, meta: call.meta.except(Waha::Ligacoes::Resumo::CHAVE)
                                                         .merge(Waha::Ligacoes::Gravacao::CHAVE => { 'estado' => 'pronta' }))
    expect { Waha::Ligacoes::NotaParaADonaJob.perform_now(call.id) }.to have_enqueued_job(Waha::Ligacoes::NotaParaADonaJob).with(call.id, 1)
    expect(notas).to be_empty
  end

  it 'a garantia não espera o resumo que se perdeu: a gravação chegou e ele não começou muito depois do fim' do
    call.update!(started_at: 1.hour.ago, meta: call.meta.except(Waha::Ligacoes::Resumo::CHAVE)
                                                      .merge(Waha::Ligacoes::Gravacao::CHAVE => { 'estado' => 'pronta' }))

    expect { Waha::Ligacoes::NotaParaADonaJob.perform_now(call.id) }.not_to have_enqueued_job(Waha::Ligacoes::NotaParaADonaJob)
    expect(notas.last.content).to include('O resumo não ficou pronto')
  end

  it 'a garantia escreve sem esperar quando não há resumo a caminho (ligação não gravada)' do
    call.update!(meta: call.meta.except(Waha::Ligacoes::Resumo::CHAVE).merge(Waha::Ligacoes::Gravacao::CHAVE => { 'estado' => 'nao_gravada' }))

    expect { Waha::Ligacoes::NotaParaADonaJob.perform_now(call.id) }.not_to have_enqueued_job(Waha::Ligacoes::NotaParaADonaJob)
    expect(notas.last.content).to include('O resumo não ficou pronto')
  end

  it 'a garantia não vira laço: na última volta escreve mesmo com a ligação presa em curso' do
    call.update!(status: 'in_progress')

    expect { Waha::Ligacoes::NotaParaADonaJob.perform_now(call.id, Waha::Ligacoes::NotaParaADonaJob::VOLTAS) }
      .not_to have_enqueued_job(Waha::Ligacoes::NotaParaADonaJob)
    expect(notas.count).to eq(1)
  end
end
