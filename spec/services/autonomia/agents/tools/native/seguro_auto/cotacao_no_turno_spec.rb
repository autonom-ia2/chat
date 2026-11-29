require 'rails_helper'

# #3281: a cotação guardada volta ao modelo em todo turno, porque o retorno das ferramentas não passa de um turno para o
# outro. Pega: "quanto é a franquia do Completo?" depois da cotação virar "não tenho o valor" e passagem para a equipe.
# Cotação real anonimizada (fixtures da Justos), sem dado pessoal.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent) { novo_agente }
  let(:recortada) { Autonomia::Seguradoras::Justos::Recortes.cotacao(JSON.parse(file_fixture('justos/cotacao_v2.json').read)) }
  let(:precos) do
    Autonomia::Agents::Tools::Native::SeguroAuto::Precos.de(
      Autonomia::Seguradoras::Justos::Recortes.preco_anual(JSON.parse(file_fixture('justos/pricing_completo.json').read))
    )
  end
  let(:planos) do
    Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto.prontos(recortada).map { |plano| plano.merge('precos' => precos) }
  end

  def novo_agente
    Autonomia::Agents::Agent.create!(account: account, name: 'Justos', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
  end

  def cotacao!(expira_em: 10.days.from_now, dono: agent)
    Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversa, agent: dono, quote_id: 'q-teste',
                                             chave_do_pedido: "chave-#{SecureRandom.hex(4)}", opcoes: recortada['opcoes'],
                                             planos: planos, gravado: { 'chave' => 'completo', 'gravacao' => 1 },
                                             veiculo: { 'marca' => 'Marca', 'modelo' => 'Marca - CARRO 1.0', 'ano_modelo' => 2020 },
                                             expira_em: expira_em)
  end

  def resumo_do(texto)
    JSON.parse(texto[texto.index('{')..])
  end

  it 'sem conversa ou sem cotação deste agente: nada' do
    cotacao!(dono: novo_agente)

    expect(described_class.texto(conversation: nil, agent: agent)).to be_nil
    expect(described_class.texto(conversation: conversa, agent: agent)).to be_nil
  end

  it 'a cotação em andamento leva os planos com preço e a franquia da colisão do Completo', :aggregate_failures do
    cotacao!

    texto = described_class.texto(conversation: conversa, agent: agent)
    resumo = resumo_do(texto)
    completo = resumo['planos'].find { |plano| plano['plano'] == 'completo' }

    expect(texto).to start_with('Cotação de seguro auto em andamento nesta conversa (dado do sistema')
    expect(resumo.keys).to eq(%w[veiculo planos ajustes plano_do_pdf renovacao condutor_jovem_no_preco])
    expect(resumo['planos'].pluck('plano')).to eq(%w[roubo_e_furto terceiros completo])
    expect(completo['coberturas']).to include(a_string_starting_with('Colisão perda total e parcial, franquia'))
    expect(completo['coberturas'].join).to include('R$')
    expect(completo.keys).to eq(%w[plano nome preco_anual a_vista parcelado coberturas])
    expect(resumo['plano_do_pdf']).to eq('completo')
    expect(resumo['veiculo']).to eq('marca_modelo' => 'Marca - CARRO 1.0', 'ano_modelo' => 2020)
  end

  it 'a validade vai em data, no fuso da conta' do
    cotacao!(expira_em: Time.zone.parse('2026-12-24 02:00:00 UTC'))
    allow(Autonomia::FerramentasProntas).to receive(:fuso_da_conta).and_return(ActiveSupport::TimeZone['America/Sao_Paulo'])

    texto = described_class.texto(conversation: conversa, agent: agent)

    expect(texto).to include('Válida até 23/12/2026:')
  end

  it 'cotação vencida: só o aviso, sem preço' do
    cotacao!(expira_em: 1.minute.ago)

    expect(described_class.texto(conversation: conversa, agent: agent)).to eq(described_class::TEXTO_VENCIDA)
  end

  it 'vale a última cotação deste agente na conversa' do
    cotacao!(expira_em: 1.minute.ago)
    cotacao!

    expect(described_class.texto(conversation: conversa, agent: agent)).to start_with('Cotação de seguro auto em andamento')
  end
end
