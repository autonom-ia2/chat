require 'rails_helper'

# #4085: o Guia faz tudo o que a pessoa pode fazer. Só fica com ela o que pede a mão: arquivo do aparelho, senha, login no
# provedor e microfone. A chave é escrita à mão, então rota renomeada ou frase esquecida apareceria só na conversa.
RSpec.describe Autonomia::Guide::ExigeAMao do
  let(:conta) { create(:account) }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:guia) { Autonomia::Guide::Acoes.new(account: conta, user: admin) }
  let(:idiomas) { %i[en pt_BR] }

  it 'as rotas existem' do
    existem = Rails.application.routes.routes.filter_map do |rota|
      recurso = Autonomia::Guide::Rotas.recurso(rota.path.spec.to_s.sub('(.:format)', ''))
      "#{rota.verb} #{recurso}" if recurso
    end

    expect(described_class::ACOES.keys - existem).to eq([])
  end

  it 'cada uma diz onde fica, em en e pt_BR' do
    faltam = described_class::ACOES.values.uniq.product(idiomas).reject { |chave, idioma| I18n.exists?("autonomia.guide.by_hand.#{chave}", idioma) }

    expect(faltam).to eq([])
  end

  it 'ficam fora do que o Guia faz, e a recusa leva a pessoa à tela', :aggregate_failures do
    expect(guia.catalogo).to include('POST campaigns', 'DELETE contacts/:id')
    expect(guia.catalogo & described_class::ACOES.keys).to eq([])
    I18n.with_locale(:pt_BR) do
      expect { guia.conferir!('POST whatsapp_calls/initiate', {}) }
        .to raise_error(Autonomia::Guide::Acoes::Recusada, I18n.t('autonomia.guide.by_hand.microfone'))
    end
  end

  # O Rodrigo ainda decide o MCP: até lá, os apps conectados seguem com a lista deles.
  describe 'os apps conectados' do
    let(:app) { Mcp::Plataforma::Acoes.new(app_name: 'App', account: conta, user: admin) }
    let(:so_na_tela) { Autonomia::Guide::SoNaTelaDosModulos::ACOES }

    it 'continuam sem o que só se faz na tela, com a frase de sempre', :aggregate_failures do
      expect(Mcp::Plataforma::Acoes.lista_so_na_tela).to eq(so_na_tela)
      expect(so_na_tela).to include('POST whatsapp_template_consent', 'DELETE contacts/:id', 'POST crm/cards/permanent_delete')
      expect(app.catalogo).to include('POST campaigns')
      expect(app.catalogo & [*so_na_tela.keys, *Autonomia::Guide::SoNaTelaDosModulos::FORA_DOS_APPS]).to eq([])
      expect(Mcp::Plataforma::Acoes.so_na_tela('DELETE contacts/:id')).to eq(I18n.t('autonomia.guide.only_on_screen.contact_delete'))
    end

    it 'têm a frase de cada uma, em en e pt_BR' do
      faltam = so_na_tela.values.uniq.product(idiomas).reject { |chave, idioma| I18n.exists?("autonomia.guide.only_on_screen.#{chave}", idioma) }

      expect(faltam).to eq([])
    end
  end
end
