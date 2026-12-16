require 'rails_helper'

# #3967 — a emissão pela ferramenta: só com a minuta na conversa e o sim do cliente. A trava contra a segunda emissão tem spec
# própria (`seguro_garantia/emissao_spec`). A Akad é de mentira (`AkadGarantia`).
RSpec.describe Autonomia::Agents::Tools::Native::EmitirSeguroGarantia do
  include AkadGarantia

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:turno) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:emissoes) { Autonomia::Agents::EmissaoDeGarantia }
  let(:cotacao) { cotacao_de_garantia(conversa, agente) }
  let(:no_turno) { Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoNoTurno }

  around { |exemplo| no_ambiente_da_akad { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 12, 16, 15, 0, 0)
    acesso_akad(agente)
    stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/installments/NoAut")
      .with(query: hash_including('number' => AkadGarantia::CERTIFICADO)).to_return(status: 200, body: akad_fixture('boletos').to_json)
  end

  def emitir(**troca)
    saida = described_class.new(agent: agente, params: aceite_da_garantia(**troca), delivery: turno).call
    saida.start_with?('{') ? JSON.parse(saida) : saida
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  it 'emite, guarda o sim do cliente sem o e-mail, e a segunda chamada não emite de novo', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao)

    expect(emitir).to include('situacao' => 'emitida', 'certificado' => AkadGarantia::CERTIFICADO, 'valor_garantido' => 'R$ 12.000,00',
                              'primeiro_vencimento' => '01/02/2030')
    expect(emitir).to include('situacao' => 'emitida', 'ja_estava_emitida' => true)
    expect(pedidos[:emissao]).to have_been_requested.once
    expect(emissoes.sole.aceite).to include('preco' => 250.0, 'parcela' => include('vezes' => 2, 'valor' => 125.0))
    expect(emissoes.sole.to_json).not_to include('cliente@exemplo.test')
    expect(Autonomia::Agents::Contratados::AcompanharGarantiaJob).to have_been_enqueued.with(emissoes.sole.id).at_least(:once)
    expect(no_turno.texto(conversation: conversa, agent: agente)).to include('"situacao":"emitida"')
  end

  it 'sem o sim, sem e-mail válido, com parcela que não existe ou com a minuta errada: nada é chamado', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao)

    expect(emitir(resumo_confirmado: false)).to eq(described_class::TEXTO_SEM_SIM)
    expect(emitir(email: 'sem-arroba', parcelas: 9)).to include('parcelas, email')
    expect(emitir(numero_da_minuta: '999')).to eq(described_class::TEXTO_SEM_COTACAO)
    expect(pedidos[:login]).not_to have_been_requested
  end

  it 'a minuta não chegou ao cliente: marca a minuta e não emite', :aggregate_failures do
    pedidos = stub_akad
    minuta_na_conversa(cotacao, status: :failed)

    expect(emitir).to eq(described_class::TEXTO_SEM_MINUTA)
    expect(turno.cartoes).to eq([described_class::Minuta.cartao(cotacao)])
    expect(pedidos[:proposta]).not_to have_been_requested
  end

  it 'a minuta não sai da Akad: passa à equipe, sem emitir', :aggregate_failures do
    stub_akad(minuta: 500)
    cotacao

    expect(emitir).to eq(described_class::TEXTO_MINUTA_FALHOU)
    expect(notas.sole).to include(AkadGarantia::MINUTA)
  end

  # Duas garantias na mesma conversa: a última cotada não pode sair no lugar da que o cliente aceitou.
  it 'emite a garantia da minuta aceita, e não a última cotada; a corrigida não vale mais', :aggregate_failures do
    stub_akad
    minuta_na_conversa(cotacao)
    cotacao_de_garantia(conversa, agente, numero: '222', chave_da_garantia: 'g-2')

    expect(emitir).to include('situacao' => 'emitida')
    expect(emissoes.sole.cotacao).to eq(cotacao)
    cotacao_de_garantia(conversa, agente, numero: '333', chave_da_garantia: 'g-2')
    expect(emitir(numero_da_minuta: '222')).to eq(described_class::TEXTO_SEM_COTACAO)
  end

  it 'contragarantia a assinar, pessoa, ou cotação em análise: é com a equipe, sem chamar a Akad', :aggregate_failures do
    pedidos = stub_akad
    [{ garantia: { contragarantia: true } }, { garantia: { pessoa: true } }, { pendente: true }].each_with_index do |caso, indice|
      cotacao_de_garantia(conversa, agente, numero: "n#{indice}", chave_da_garantia: "c#{indice}", **caso)

      expect(emitir(numero_da_minuta: "n#{indice}")).to eq(described_class::TEXTO_DA_EQUIPE)
    end
    expect(notas.size).to eq(3)
    expect(pedidos[:login]).not_to have_been_requested
  end

  it 'o preço mudou na proposta: não emite, e a cotação antiga não volta como repetida', :aggregate_failures do
    pedidos = stub_akad(proposta: akad_fixture('cotacao').merge('totalAmount' => 300.0))
    minuta_na_conversa(cotacao)

    expect(emitir).to eq(described_class::TEXTO_VENCIDA)
    expect(cotacao.reload).to be_vencida
    expect(pedidos[:emissao]).not_to have_been_requested
  end

  it 'a Akad não confirmou: a equipe confere, e chamar de novo não emite', :aggregate_failures do
    pedidos = stub_akad(emissao: 502)
    minuta_na_conversa(cotacao)

    2.times { expect(emitir).to eq(described_class::TEXTO_INCERTA) }
    expect(pedidos[:emissao]).to have_been_requested.once
    expect(notas.sole).to include('pode ter sido emitida', AkadGarantia::MINUTA)
    expect(no_turno.texto(conversation: conversa, agent: agente)).to include('em_conferencia')
  end

  it 'a Akad recusou a emissão: nada saiu, e a equipe fica sabendo', :aggregate_failures do
    stub_akad
    stub_request(:post, "#{AkadGarantia::API}/checkout/api/checkout")
      .to_return(status: 400, body: akad_fixture('cotacao_segurado_nao_aceito').to_json)
    minuta_na_conversa(cotacao)

    expect(emitir).to eq(described_class::TEXTO_RECUSADA)
    expect(emissoes.count).to eq(0)
    expect(notas.size).to eq(1)
  end

  describe 'o contexto do turno seguinte' do
    it 'leva cada garantia uma vez, a mais nova primeiro, sem documento de ninguém', :aggregate_failures do
      minuta_na_conversa(cotacao)
      cotacao_de_garantia(conversa, agente, numero: '222', chave_da_garantia: 'g-2', expira_em: 1.hour.ago)

      texto = no_turno.texto(conversation: conversa, agent: agente)

      expect(texto.index('222')).to be < texto.index(AkadGarantia::MINUTA)
      expect(texto).to include('"vencida":true', '"minuta_enviada":true', 'R$ 250,00')
      expect(texto).not_to include(AkadGarantia::ORGAO, 'ACACIAS', '44.44')
    end

    it 'a cotação em análise vai sem o preço, e a ligação não a retoma', :aggregate_failures do
      cotacao_de_garantia(conversa, agente, pendente: true)

      expect(no_turno.texto(conversation: conversa, agent: agente)).not_to include('R$')
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to be_nil
    end

    it 'a primeira frase da ligação acompanha em que pé a garantia está', :aggregate_failures do
      cotacao
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to include('já tinha cotado')
      minuta_na_conversa(cotacao)
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to include('te mandei pelo WhatsApp a minuta')
      cotacao.update!(expira_em: 1.hour.ago)
      expect(no_turno.abertura(conversation: conversa, agent: agente)).to include('o preço já venceu')
    end

    it 'sem cotação, nada' do
      expect(no_turno.texto(conversation: conversa, agent: agente)).to be_nil
    end
  end
end
