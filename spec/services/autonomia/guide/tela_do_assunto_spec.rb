require 'rails_helper'

# #4083 — sem saber se a ação foi feita, o cartão leva a pessoa à tela onde ela vê.
RSpec.describe Autonomia::Guide::TelaDoAssunto do
  it 'toda ação que não volta ou que depende do pedido tem uma tela' do
    esperam = Autonomia::Guide::ClassesDasAcoes::POR_CLASSE.values_at('confirma', 'depende').flatten
    sem_tela = esperam.reject { |acao| described_class.de(acao) }

    expect(sem_tela).to eq([])
  end

  # O aviso do que ficou na dúvida manda tocar num botão (`SemConfirmar`).
  it 'todo assunto que alcança um cliente tem uma tela' do
    sem_tela = Autonomia::Guide::AlvoDoPasso::ASSUNTOS.reject { |assunto| described_class.de("POST #{assunto}") }

    expect(sem_tela).to eq([])
  end

  # A mesma lista que o painel confere antes de mostrar o botão.
  it 'toda tela é uma das que o Guia pode abrir' do
    registro = Rails.root.join('app/javascript/dashboard/helper/guideRouteRegistry.js').read

    expect(described_class::TELAS.values.uniq.reject { |tela| registro.include?("'#{tela}',") }).to eq([])
  end

  it 'o assunto mais específico vence', :aggregate_failures do
    expect(described_class.de('POST crm/meetings/:id/remind')).to eq(['crm_calendar_index', {}])
    expect(described_class.de('POST crm/cards/:card_id/automacoes/:id/parar')).to eq(['crm_kanban_index', {}])
    expect(described_class.de('DELETE portals/:id')).to eq(['portals_index', { navigationPath: 'portals_articles_index' }])
    expect(described_class.de('POST recurso_que_nao_existe')).to be_nil
  end
end
