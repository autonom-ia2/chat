# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Autonomia::Insurance::Connector do
  # #3958: fora do ar, quem chamar leva um erro de configuração, nunca a resposta de mentira do `mock`.
  it 'desligado, não entrega conector nenhum' do
    with_modified_env('INSURANCE_CONNECTOR_MODE' => 'desligado') do
      expect { described_class.client }.to raise_error(described_class::Error) { |erro| expect(erro.kind).to eq(:config) }
    end
  end
end
