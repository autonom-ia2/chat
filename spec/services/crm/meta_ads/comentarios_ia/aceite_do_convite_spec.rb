require 'rails_helper'

# #4039: a segunda leitura, pelo Classificador, que é quem a chama. O modelo é dublado; a régua com ele de verdade é a
# cuidar_pedido_do_material_eval_spec.rb.
RSpec.describe Crm::MetaAds::ComentariosIa::AceiteDoConvite do
  let(:account) { create(:account) }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, note: nil, para_quem: nil, assunto_proibido: 'parcerias') }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:convida) { true }
  let(:convite) { instance_double(Crm::MetaAds::ComentariosIa::ConviteDaLegenda, convida?: convida) }
  let(:modelo) { Crm::MetaAds::ComentariosIa::Classificador }

  before do
    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    aceite(true, 0.95)
  end

  def primeira(decisao, certeza = 0.9)
    allow(cliente).to receive(:create).with(hash_including(schema: hash_including(name: 'meta_ads_comment_decision')))
                                      .and_return({ text: { decision: decisao, certainty: certeza, reason: 'Primeira leitura.' }.to_json })
  end

  def segunda
    receive(:create).with(hash_including(schema: described_class::SCHEMA))
  end

  def aceite(aceitou, certeza)
    allow(cliente).to segunda.and_return({ text: { accepted: aceitou, certainty: certeza, reason: 'Segunda leitura.' }.to_json })
  end

  def avaliar(texto = 'QUERO', tela: false, pai: nil)
    modelo.new(care: care, legenda: 'Comente TIME e receba o e-book', foto: 'Um caderno.', tela: tela, cliente: cliente, convite: convite)
          .avaliar!(texto, pai: pai)
  end

  def perguntou_de_novo
    have_received(:create).with(hash_including(schema: described_class::SCHEMA))
  end

  it 'aceitou, sem o "para quem": é o pedido de sempre, no privado ou, só no comentário, com o dono', :aggregate_failures do
    primeira('no_reply')
    expect(avaliar).to have_attributes(chave: 'private', escolha: 'private', certeza: 0.95, motivo: 'Segunda leitura.', pedido: 'material_request')

    care.update!(modes: ['comment'])
    primeira('public')
    expect(avaliar).to have_attributes(chave: 'material_request', escolha: 'material_request')
  end

  it 'aceitou, com o "para quem": fica com o dono, porque a primeira leitura disse que a pessoa não se encaixa' do
    care.update!(para_quem: 'Quem é dono de loja')
    primeira('no_reply')

    expect(avaliar).to have_attributes(chave: 'material_off_criterion', escolha: 'material_off_criterion', pedido: 'material_request')
  end

  it 'não aceitou: vale a primeira leitura' do
    aceite(false, 0.9)
    primeira('no_reply')

    expect(avaliar('que legal!')).to have_attributes(chave: 'no_reply', certeza: 0.9, motivo: 'Primeira leitura.', pedido: nil)
  end

  it 'na dúvida, para os dois lados: sem decisão, e o comentário fica com o dono', :aggregate_failures do
    primeira('no_reply')
    [true, false].each do |aceitou|
      aceite(aceitou, 0.6)
      expect(avaliar).to have_attributes(chave: nil, escolha: 'no_reply', certeza: 0.6, pedido: 'material_unsure')
    end
  end

  it 'a primeira leitura também diz se foi ou pode ter sido um pedido, sem perguntar de novo; reclamação e propaganda, não', :aggregate_failures do
    { ['private', 0.9] => 'material_request', ['price', 0.9] => 'material_unsure', ['private', 0.6] => 'material_unsure',
      ['no_reply', 0.6] => 'material_unsure', ['to_you', 0.9] => nil, ['to_you', 0.6] => nil, ['hide', 0.6] => nil }.each do |lido, pedido|
      primeira(*lido)
      expect(avaliar).to have_attributes(escolha: lido.first, pedido: pedido)
    end
    expect(cliente).not_to perguntou_de_novo
  end

  it 'lê a legenda, a foto, o comentário de cima e o comentário, como dado' do
    primeira('no_reply')
    avaliar('eu também', pai: 'QUERO')

    entrada = { caption: 'Comente TIME e receba o e-book', photo: 'Um caderno.', parent_comment: 'QUERO', comment: 'eu também' }
    expect(cliente).to have_received(:create).with(
      hash_including(schema: described_class::SCHEMA, timeout: described_class::PRAZO, model: described_class::MODEL, input: entrada.to_json)
    )
  end

  it 'reclamação, propaganda, assunto do dono e o que já vai sair não passam por ela', :aggregate_failures do
    %w[to_you hide owner_topic private price].each do |decisao|
      primeira(decisao)
      expect(avaliar.chave).to eq(decisao)
    end
    expect(cliente).not_to perguntou_de_novo
  end

  describe 'num post sem convite' do
    let(:convida) { false }

    it 'não pergunta, e a dúvida é a de sempre', :aggregate_failures do
      primeira('no_reply')
      expect(avaliar.chave).to eq('no_reply')
      primeira('no_reply', 0.6)
      expect(avaliar).to have_attributes(chave: nil, pedido: nil)
      expect(cliente).not_to perguntou_de_novo
    end
  end

  it 'a IA não respondeu, ou respondeu torto: o motor tenta de novo; na tela, conta como sem certeza', :aggregate_failures do
    primeira('no_reply')
    [{ text: '{' }, { text: { accepted: 'sim', certainty: 0.9 }.to_json }].each do |resposta|
      allow(cliente).to segunda.and_return(resposta)
      expect { avaliar }.to raise_error(described_class::SemResposta) { |erro|
        expect(erro).to be_a(modelo::Indisponivel)
        expect(erro.avaliacao).to have_attributes(chave: nil, escolha: 'no_reply', pedido: 'material_unsure')
      }
      expect(avaliar(tela: true)).to have_attributes(chave: nil, escolha: 'no_reply')
    end
    expect(cliente).to have_received(:create).with(hash_including(schema: described_class::SCHEMA, timeout: described_class::PRAZO_NA_TELA)).twice
  end

  it 'na tela, as três perguntas cabem nos 15 s da requisição' do
    convite_na_tela = Crm::MetaAds::ComentariosIa::ConviteDaLegenda::PRAZO_NA_TELA

    expect(convite_na_tela + modelo::PRAZO + described_class::PRAZO_NA_TELA).to be < 15
  end
end
