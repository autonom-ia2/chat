require 'rails_helper'

# #4039: em post sem convite, o pedido ao modelo é o de antes, letra por letra. A referência (spec/fixtures/comentarios_ia/
# pedidos_sem_convite.json) é a impressão digital das instruções, da entrada e do esquema que o Classificador da main montava antes da
# #4039 (commit 9cbf5764a0), em todas as combinações do cuidado. Mudou o pedido de propósito, fora do convite? Meça de novo com a IA e
# troque a referência no mesmo PR.
RSpec.describe Crm::MetaAds::ComentariosIa::Classificador do
  let(:account) { create(:account) }
  let(:legenda) { 'Esse é o nosso time 💙' }
  let(:modos) { { 'so no privado' => ['private'], 'so no comentario' => ['comment'], 'nos dois' => %w[comment private] } }
  let(:oferta) { { 'offer' => 'E-book Time de vendas', 'price' => 'R$ 29', 'how' => 'no Direct' } }
  let(:referencia) { JSON.parse(Rails.root.join('spec/fixtures/comentarios_ia/pedidos_sem_convite.json').read) }

  before do
    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
  end

  # Cada combinação, com o nome dela na referência.
  def combinacoes
    opcoes = [['para quem', { para_quem: 'Quem perguntar o preço' }], ['ficha', { offer: oferta }],
              ['assunto do dono', { assunto_proibido: 'reembolso' }], ['foto', { foto: 'Um caderno azul. R$ 29.' }],
              ['resposta', { pai: 'Tem em azul?' }]]
    modos.to_a.product((0..opcoes.size).flat_map { |quantas| opcoes.combination(quantas).to_a }).to_h do |(modo, modes), escolhidas|
      [[modo, *escolhidas.map(&:first)].join(', '), { modes: modes, offer: nil }.merge(*escolhidas.map(&:last))]
    end
  end

  def digital(combinacao, convida:)
    pedido = nil
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create) do |**argumentos|
      pedido = argumentos.values_at(:instructions, :input, :schema)
      { text: { decision: 'no_reply', certainty: 0.9, reason: 'x' }.to_json }
    end
    care = Crm::MetaAdsCommentCare.new(account: account, note: 'Atendo até as 18h', **combinacao.except(:foto, :pai))
    convite = instance_double(Crm::MetaAds::ComentariosIa::ConviteDaLegenda, convida?: convida)
    described_class.new(care: care, legenda: legenda, foto: combinacao[:foto], cliente: cliente, convite: convite)
                   .avaliar!('TIME', pai: combinacao[:pai])
    Digest::SHA256.hexdigest(pedido.to_json)
  end

  it 'sem convite na legenda, instruções, entrada e esquema são os de antes da #4039, em todas as combinações' do
    pedidos = combinacoes.transform_values { |combinacao| digital(combinacao, convida: false) }

    expect(pedidos.size).to eq(96)
    expect(pedidos).to eq(referencia)
  end

  it 'com o convite, o pedido muda em todas: a comparação de cima não passa por acaso' do
    iguais = combinacoes.select { |nome, combinacao| digital(combinacao, convida: true) == referencia.fetch(nome) }

    expect(iguais).to be_empty
  end
end
