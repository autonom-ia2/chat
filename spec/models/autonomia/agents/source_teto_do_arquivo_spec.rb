require 'rails_helper'

# #3540 — o teto do arquivo por formato mora no servidor: Word, PowerPoint e planilha até 50 MB (têm teto de leitura), o
# PDF e o texto até 25 MB. O tamanho do blob é trocado no teste, para não montar um arquivo de 50 MB.
RSpec.describe Autonomia::Agents::Source do
  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }

  def erros_de(tipo, megas)
    fonte = described_class.new(account: account, agent: agent, source_type: tipo, reference: "arquivo.#{tipo}", status: :pending)
    fonte.file.attach(io: StringIO.new('x'), filename: "arquivo.#{tipo}", content_type: 'application/octet-stream')
    allow(fonte.file.blob).to receive(:byte_size).and_return(megas.megabytes)
    fonte.valid?
    fonte.errors[:base]
  end

  it 'accepts Word, PowerPoint and spreadsheet up to 50 MB', :aggregate_failures do
    %w[docx pptx xlsx].each do |tipo|
      expect(erros_de(tipo, 49)).not_to include(I18n.t('autonomia.source.arquivo_grande', mb: 50))
      expect(erros_de(tipo, 51)).to include(I18n.t('autonomia.source.arquivo_grande', mb: 50))
    end
  end

  it 'keeps PDF and the text formats at 25 MB', :aggregate_failures do
    %w[pdf txt md json csv].each do |tipo|
      expect(erros_de(tipo, 24)).not_to include(I18n.t('autonomia.source.arquivo_grande', mb: 25))
      expect(erros_de(tipo, 26)).to include(I18n.t('autonomia.source.arquivo_grande', mb: 25))
    end
  end
end
