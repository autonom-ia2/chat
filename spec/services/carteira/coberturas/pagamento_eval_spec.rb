require 'rails_helper'

# BATERIA PAGA DO PAGAMENTO (#4146), DESLIGADA POR PADRÃO: o que o modelo lê de apólices fictícias, contra o gabarito de
# spec/fixtures/carteira/pagamento_bateria.json. Mede o que a conferência na página não vê: a data que não é de parcela, a tabela de
# opções que não diz qual foi a dele, o endosso e a parcela de outro segurado. No gabarito, null é o que não pode vir.
#
# AUTONOMIA_EVAL_PAGO=1 PAGAMENTO_EVAL=1 OPENAI_API_KEY=<chave de desenvolvimento> bundle exec rspec <este arquivo>
RSpec.describe Carteira::Coberturas::Pagamento, :aggregate_failures do
  ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['PAGAMENTO_EVAL'] == '1'

  let(:account) { conta_com_carteira }

  before do
    allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
    WebMock.allow_net_connect!
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  JSON.parse(Rails.root.join('spec/fixtures/carteira/pagamento_bateria.json').read).each do |caso|
    it caso['caso'], skip: ('avaliação paga desligada' unless ligada) do
      cliente = Crm::Ai::ResponsesClient.new(credential: { api_key: ENV.fetch('OPENAI_API_KEY'), api_base: 'https://api.openai.com', source: :eval },
                                             feature: described_class::FEATURE, account: account)
      paginas = caso['paginas'].map { |numero, texto| Carteira::Leitor::Paginas::Pagina.new(numero: numero, texto: texto) }
      lido = described_class.new(account: account, cliente: cliente).call(paginas, documento: caso['documento'])
      outros = lido['outros_segurados']
      lido = lido['pagamento']

      expect(lido.except('corretor')).to be_empty if caso['pagamento'].empty?
      caso['pagamento'].each { |campo, valor| expect(lido[campo]).to eq(valor), "#{campo}: #{lido[campo].inspect}" }
      expect(outros).to be(caso['outros_segurados'] == true)
      expect(lido['incompleta']).to be_nil unless Array(caso['livre']).include?('parcelas')
    end
  end
end
