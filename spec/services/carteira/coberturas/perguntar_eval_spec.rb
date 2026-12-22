require 'rails_helper'

# BATERIA PAGA DAS COBERTURAS (#4030), DESLIGADA POR PADRÃO: o que o modelo lê de apólices fictícias, contra o gabarito de
# spec/fixtures/carteira/coberturas_bateria.json. Mede o que a conferência na página não vê: a coluna certa da tabela, a
# cobertura só explicada nas condições gerais, a de outro segurado, a não contratada e o telefone que é do corretor.
#
# AUTONOMIA_EVAL_PAGO=1 COBERTURAS_EVAL=1 OPENAI_API_KEY=<chave de desenvolvimento> bundle exec rspec <este arquivo>
RSpec.describe Carteira::Coberturas::Perguntar, :aggregate_failures do
  ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['COBERTURAS_EVAL'] == '1'

  let(:account) { conta_com_carteira }

  before do
    allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
    WebMock.allow_net_connect!
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  JSON.parse(Rails.root.join('spec/fixtures/carteira/coberturas_bateria.json').read).each do |caso|
    it caso['caso'], skip: ('avaliação paga desligada' unless ligada) do
      cliente = Crm::Ai::ResponsesClient.new(credential: { api_key: ENV.fetch('OPENAI_API_KEY'), api_base: 'https://api.openai.com', source: :eval },
                                             feature: described_class::FEATURE, account: account)
      paginas = caso['paginas'].map { |numero, texto| Carteira::Leitor::Paginas::Pagina.new(numero: numero, texto: texto) }
      lidas = described_class.new(account: account, cliente: cliente).call(paginas, documento: caso['documento'])
      expect(lidas.slice('numero', 'fim_vigencia')).to eq(caso.slice('numero', 'fim_vigencia')) if caso['numero']
      expect(lidas['incompleta']).to be(true) if caso['endosso']
      linhas = lidas['linhas']

      expect(linhas).to be_empty if caso['vazia']
      caso['nao_tem'].each { |nome| expect(linhas.pluck('nome')).not_to include(a_string_including(nome)) }
      caso['tem'].each do |nome, campos|
        achadas = linhas.select { |linha| linha['nome'].downcase.include?(nome.downcase) }
        expect(achadas.size).to eq(1), "#{nome}: #{achadas.size} linhas"
        livres = Array(caso['livre']) + Array(caso.dig('livre_em', nome))
        campos.to_h.except(*livres).each { |campo, valor| expect(achadas.first[campo]).to eq(valor), "#{nome}: #{campo}" }
      end
    end
  end
end
