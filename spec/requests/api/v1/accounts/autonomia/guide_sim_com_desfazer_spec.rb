require 'rails_helper'

# #4085 — o "Sim, pode fazer" do cartão termina no "O que eu fiz", com o Desfazer, como o pedido escrito.
RSpec.describe 'Guia da Plataforma — o "Sim" do cartão com Desfazer', type: :request do
  let(:queda) { Class.new(Exception) } # rubocop:disable Lint/InheritException
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: account, user: admin, titulo: 'etiqueta') }
  let(:criar) { { descricao: 'Criar a etiqueta vip.', corpo: { title: 'vip' } } }

  before { allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true) }

  def cartao(acao, dados)
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'e agora?', tela: 'home')
    descricao = Autonomia::Guide::Acoes.new(account: account, user: admin).descrever(acao, dados)
    turno.tap { turno.update!(status: 'done', acao: { nome: acao, dados: dados, descricao: descricao }) }
  end

  def tocar(turno, repetir: false)
    chamar("acoes/#{repetir ? 'repetir' : 'executar'}",
           { acao: turno.acao['nome'], dados: turno.acao['dados'], pedido_id: turno.pedido_id })
  end

  def chamar(caminho, corpo = {})
    post "/api/v1/accounts/#{account.id}/autonomia/guide/#{caminho}", params: corpo, headers: admin.create_new_auth_token, as: :json
    response.parsed_body
  end

  it 'devolve o que foi feito, e o Desfazer tira', :aggregate_failures do
    turno = cartao('POST labels', criar)

    feito = tocar(turno)['execucao']

    expect(feito).to include('desfazivel' => true)
    expect(feito['passos']).to contain_exactly(include('frase' => 'Criar a etiqueta vip.', 'ok' => true))
    expect(turno.reload.para_tela).to include('acao_execucao' => include('id' => feito['id'], 'desfazivel' => true), 'execucao' => nil)

    chamar("execucoes/#{feito['id']}/desfazer")
    expect(account.labels.exists?(title: 'vip')).to be(false)
  end

  it 'o segundo toque não repete, e traz o mesmo feito', :aggregate_failures do
    turno = cartao('POST labels', criar)
    feito = tocar(turno)['execucao']

    expect(tocar(turno)).to include('acao_estado' => 'feita', 'execucao' => include('id' => feito['id']))
    expect(chamar('acoes/recusar', { pedido_id: turno.pedido_id })).to include('execucao' => include('id' => feito['id']))
    expect(account.labels.where(title: 'vip').count).to eq(1)
  end

  it 'o servidor caiu depois de fazer: a repetição acha o feito, com o Desfazer', :aggregate_failures do
    turno = cartao('POST labels', criar)
    caiu = false
    allow_any_instance_of(Autonomia::Guide::AcaoConfirmada).to receive(:registrar).and_wrap_original do |original, *args| # rubocop:disable RSpec/AnyInstance
      next original.call(*args) if caiu

      caiu = true
      raise queda, 'corte dos 15s'
    end
    tocar(turno)
    expect(turno.reload.acao_estado).to eq('comecou')

    expect(tocar(turno, repetir: true)).to include('execucao' => include('desfazivel' => true))
    expect(account.labels.where(title: 'vip').count).to eq(1)
  end

  it 'só a anotação falhou: diz que foi feita, sem prometer Desfazer', :aggregate_failures do
    turno = cartao('POST labels', criar)
    allow(Autonomia::Guide::Diario).to receive(:persistir).and_raise(ActiveRecord::StatementInvalid, 'fora')

    expect(tocar(turno)).to eq('mensagem' => I18n.t('autonomia.guide.done'))
    expect(account.labels.exists?(title: 'vip')).to be(true)
    expect(Autonomia::Guide::Execucao.resumos(Autonomia::Guide::Execucao.de(account, admin))).to eq([])
  end

  it 'recusada pela plataforma: o motivo fica no cartão', :aggregate_failures do
    create(:label, account: account, title: 'vip')
    turno = cartao('POST labels', criar)

    resposta = tocar(turno)

    expect(resposta).to include('acao_estado' => 'falhou')
    expect(resposta).not_to include('execucao')
    expect(turno.reload.para_tela['acao_execucao']).to be_nil
  end

  it 'passado o prazo, fica o que foi feito, sem Desfazer' do
    turno = cartao('POST labels', criar)
    tocar(turno)
    Autonomia::Guide::Execucao.de(account, admin).destroy_all

    expect(turno.reload.para_tela['acao_execucao']).to include('vencida' => true, 'passos' => [include('frase' => 'Criar a etiqueta vip.')])
  end

  it 'desfeita, continua desfeita depois do prazo; e o que acabou de ser desfeito espera um dia', :aggregate_failures do
    turno = cartao('POST labels', criar)
    execucao = Autonomia::Guide::Execucao.find(tocar(turno).dig('execucao', 'id'))
    chamar("execucoes/#{execucao.id}/desfazer")
    execucao.update!(expira_em: 1.minute.ago)

    Autonomia::Guide::LimparExecucoesJob.perform_now
    expect(Autonomia::Guide::Execucao.exists?(execucao.id)).to be(true)

    travel_to(2.days.from_now) { Autonomia::Guide::LimparExecucoesJob.perform_now }
    expect(Autonomia::Guide::Execucao.exists?(execucao.id)).to be(false)
    expect(turno.reload.para_tela['acao_execucao']).to include('vencida' => true, 'desfeita_em' => be_present,
                                                               'relatorio' => include('desfeitas' => 1))
  end

  it 'o que ficou porque outra pessoa mexeu continua dito no passo, depois do prazo' do
    etiqueta = create(:label, account: account, title: 'vip', description: 'antes')
    turno = cartao('PATCH labels/:id', { descricao: 'Mudar a descrição.', caminho: { id: etiqueta.id }, corpo: { description: 'do Guia' } })
    feito = tocar(turno)['execucao']
    etiqueta.reload.update!(description: 'de outra pessoa')
    chamar("execucoes/#{feito['id']}/desfazer")
    Autonomia::Guide::Execucao.find(feito['id']).destroy!

    expect(turno.reload.para_tela['acao_execucao']['passos']).to contain_exactly(include('ficou' => 'tudo'))
  end

  it 'a memória do Guia sabe que a ideia aceita foi desfeita' do
    feito = tocar(cartao('POST labels', criar))['execucao']
    chamar("execucoes/#{feito['id']}/desfazer")

    expect(Autonomia::Guide::Memorias::Feitos.new(account: account, user: admin).bloco).to include('foi feito; depois, desfeito')
  end
end
