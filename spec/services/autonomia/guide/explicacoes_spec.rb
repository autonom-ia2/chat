require 'rails_helper'

# A lista de todas as explicações e a ferramenta que abre a escolhida (#4082). O manual aqui é pequeno e escrito à mão para
# a regra ficar à vista; o último exemplo confere o manual de verdade.
RSpec.describe Autonomia::Guide::Explicacoes do
  let(:conta) { create(:account) }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:atendente) { create(:user, account: conta, role: :agent) }
  let(:fluxos) do
    [fluxo('Fixar conversa', 'papel `administrator` ou `agent`'),
     fluxo('Conectar o WhatsApp', 'feature flag `inbox_management`; papel `administrator`'),
     fluxo('Ver a carteira', 'feature flag `companies`; papel `administrator` ou `agent`'),
     fluxo('Falar com o Guia', nil)]
  end

  before do
    conta.enable_features!('inbox_management')
    conta.disable_features!('companies')
  end

  def fluxo(titulo, gate)
    ["### #{titulo}", '- intent: como faço?', ("- gate: #{gate}" if gate), "- passos: 1. Passo de #{titulo}.", '- falas: me ajuda'].compact.join("\n")
  end

  def com_o_manual(lista = fluxos) = allow(Autonomia::Guide::Seed).to receive(:fluxos).with(conta).and_return(lista)

  def contexto(pessoa, **) = Autonomia::Guide::Contexto.new(account: conta, user: pessoa, **)

  def abrir(operador, **params)
    Autonomia::Agents::Tools::Native::GuiaExplicacao.new(agent: nil, params: params.stringify_keys, operador: operador).call
  end

  it 'mostra os títulos numerados e tira o recurso desligado na conta', :aggregate_failures do
    com_o_manual
    bloco = contexto(admin).explicacoes.bloco

    expect(bloco).to include("\n1 Fixar conversa\n2 Conectar o WhatsApp\n4 Falar com o Guia")
    expect(bloco).not_to include('Ver a carteira')
    expect(bloco).not_to include('Quem administra a conta faz')
  end

  it 'para quem atende, separa o que é de quem administra em vez de esconder' do
    com_o_manual

    expect(contexto(atendente).explicacoes.bloco)
      .to match(/pode fazer:\n1 Fixar conversa\n4 Falar com o Guia\nQuem administra a conta faz.*:\n2 Conectar o WhatsApp\]\z/)
  end

  it 'abre a explicação inteira pelo número, sem as falas que só servem à busca', :aggregate_failures do
    com_o_manual
    texto = abrir(contexto(atendente), numero: 2)

    expect(texto).to include('### Conectar o WhatsApp', 'papel `administrator`', 'Passo de Conectar o WhatsApp.')
    expect(texto).not_to include('- intent:', '- falas:')
  end

  it 'não abre a do recurso desligado nem a que não existe' do
    com_o_manual

    expect([3, 99].map { |numero| abrir(contexto(admin), numero: numero) }).to all(start_with('Não há explicação'))
  end

  it 'na mesma pergunta, não manda o mesmo texto duas vezes e conta uma só', :aggregate_failures do
    com_o_manual
    registro = Autonomia::Guide::Registro.new
    operador = contexto(admin, registro: registro)

    expect(abrir(operador, numero: 1)).to include('Passo de Fixar conversa.')
    expect(abrir(operador, numero: 1)).to include('já veio nesta pergunta')
    abrir(operador, numero: 2)
    expect(registro.diagnostico['explicacoes_abertas']).to eq(['Fixar conversa', 'Conectar o WhatsApp'])
  end

  it 'a comprida vem em partes, cada uma dentro do que o modelo recebe', :aggregate_failures do
    com_o_manual(["### Longa\n- passos: #{'a' * 8_000}fim"])
    operador = contexto(admin)
    partes = [abrir(operador, numero: 1), abrir(operador, numero: 1, parte: 2)]

    expect(partes.map(&:length)).to all(be < Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS)
    expect(partes.first).to end_with('[parte 1 de 2]')
    expect(partes.last).to end_with('fim')
  end

  it 'no manual de verdade, todo recurso do gate existe e toda explicação tem título', :aggregate_failures do
    fluxos_de_verdade = Autonomia::Guide::Seed.fluxos(conta)
    recursos = fluxos_de_verdade.flat_map do |fluxo|
      Autonomia::Guide::Gate.recursos(fluxo.lines(chomp: true).find { |linha| linha.start_with?('- gate:') }.to_s.delete_prefix('- gate:'))
    end

    expect(recursos.uniq - Featurable::FEATURE_LIST.pluck('name')).to be_empty
    expect(described_class.new(account: conta, account_user: nil).bloco.lines.size).to be > 100
  end
end
