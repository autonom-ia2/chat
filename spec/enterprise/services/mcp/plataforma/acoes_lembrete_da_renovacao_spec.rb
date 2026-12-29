require 'rails_helper'

# #4143: o lembrete da renovação ligado passa a falar com os clientes sozinho. O app conectado pede a confirmação da pessoa
# antes de ligar; desligar e mudar o funil têm desfazer.
RSpec.describe Mcp::Plataforma::Acoes do
  let(:conta_e_admin) { create_account_and_user }
  let(:acoes) { described_class.new(app_name: 'App', account: conta_e_admin.first, user: conta_e_admin.last) }

  def desfazivel?(corpo)
    acoes.desfazivel?('PUT relacionamentos/seguros/renovacoes', { corpo: corpo })
  end

  it 'ligar pede confirmação, com a chave escrita de qualquer jeito' do
    expect(desfazivel?({ avisarCliente: true })).to be(false)
    expect(desfazivel?({ 'avisarCliente' => 'true' })).to be(false)
  end

  it 'com o lembrete já ligado, ligar de novo ou trocar o WhatsApp segue direto; a cotação continua pedindo' do
    Carteira::RenovacaoConfig.create!(account: conta_e_admin.first, user: conta_e_admin.last, aviso_ligado_em: 1.day.ago)

    expect(desfazivel?({ avisarCliente: true })).to be(true)
    expect(desfazivel?({ avisarCliente: true, avisoCaixaId: 1 })).to be(true)
    expect(desfazivel?({ avisarCliente: true, quemCota: 'robo' })).to be(false)
  end

  it 'desligar e mudar os dias seguem direto' do
    expect(desfazivel?({ avisarCliente: false })).to be(true)
    expect(desfazivel?({ funilId: 1, etapaId: 2, dias: 45 })).to be(true)
  end

  # O formato gerado precisa ter os campos desta ação: sem eles, o pedido é recusado antes de perguntar.
  it 'aceita ligar, e a pessoa vê o que vai mudar; desligar segue sem perguntar', :aggregate_failures do
    acao = 'PUT relacionamentos/seguros/renovacoes'
    cartao = acoes.descrever(acao, { corpo: { avisarCliente: true }, descricao: 'Ligar o lembrete da renovação' })

    expect(cartao).to include(frase: 'Ligar o lembrete da renovação',
                              detalhe: a_string_including(I18n.t('autonomia.guide.fields.avisarCliente')))
    expect { acoes.conferir!(acao, { corpo: { avisarCliente: false } }) }.not_to raise_error
  end
end
