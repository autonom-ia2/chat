require 'rails_helper'

# O kill-switch da busca nativa e o limite de sites (#3279): `sites` vira `filters.allowed_domains` da Responses API.
RSpec.describe Crm::Ai::WebSearch do
  around do |example|
    with_modified_env(AI_WEB_SEARCH_ENABLED: 'true') { example.run }
  end

  it 'sem sites, a busca de sempre', :aggregate_failures do
    expect(described_class.tools).to eq(described_class::TOOL)
    expect(described_class.tools(sites: [])).to eq(described_class::TOOL)
  end

  it 'com sites, a busca só neles' do
    expect(described_class.tools(sites: %w[justos.com.br susep.gov.br]))
      .to eq([{ type: 'web_search', filters: { allowed_domains: %w[justos.com.br susep.gov.br] } }])
  end

  it 'desligada, nada, com ou sem sites', :aggregate_failures do
    with_modified_env(AI_WEB_SEARCH_ENABLED: 'false') do
      expect(described_class.tools).to be_nil
      expect(described_class.tools(sites: %w[justos.com.br])).to be_nil
    end
  end
end
