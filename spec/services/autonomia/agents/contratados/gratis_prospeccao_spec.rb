require 'rails_helper'

# #3912 — a Prospecção no mesmo período grátis e na mesma pausa dos agentes cobrados. Ela não tem agente: os dias contam
# do plano (o "Quero testar grátis" grava o começo), a marca do super admin é a liberação, e sem plano os dias não
# contam. CAMINHO DO DINHEIRO: cada fronteira tem um exemplo.
RSpec.describe Autonomia::Agents::Contratados::Gratis do
  let(:account) { create(:account) }
  let(:chave) { 'prospeccao' }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  # 10:00 UTC = 07:00 de 02/11 em São Paulo: o último dia grátis é 09/11, inteiro; a pausa começa à meia-noite de 10/11.
  let(:comeco) { Time.zone.local(2026, 11, 2, 10, 0, 0) }

  def comecar(quando: comeco)
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: quando)
  end

  def estado_em(momento) = described_class.estado(account, chave, agora: momento)

  it 'sem plano e sem a marca: os dias inteiros da instalação, sem contar (a conta ainda não começou)' do
    expect(estado_em(comeco)).to have_attributes(situacao: 'gratis', dias_restantes: 7, ultimo_dia_gratis: nil)
    expect(described_class.para_tela(account, chave)).to include('preco_mensal_centavos' => 4_700, 'dias_gratis' => 7)
  end

  it 'com o plano da oferta: 7 dias a partir do começo, o último dia inteiro, e pausa no dia seguinte' do
    comecar

    expect(estado_em(comeco)).to have_attributes(situacao: 'gratis', dias_restantes: 7)
    expect(estado_em(sao_paulo.local(2026, 11, 9, 23, 59))).to have_attributes(situacao: 'gratis', dias_restantes: 0)
    expect(estado_em(sao_paulo.local(2026, 11, 10, 0, 0))).to have_attributes(situacao: 'pausado')
  end

  it 'a marca do super admin é a liberação: sem plano, ou com o plano em pausa, nunca pausa' do
    Autonomia::Prospecting::Config.enable_for!(account)
    expect(estado_em(comeco).situacao).to eq('liberado')

    comecar(quando: comeco - 30.days)
    expect(estado_em(comeco).situacao).to eq('liberado')
    expect(described_class.para_tela(account, chave)).to include('situacao' => 'liberado', 'liberado_por' => 'liberacao')
  end

  it 'o plano liberado sem começo (contas atuais): se a liberação sair, conta da criação do plano' do
    plano = travel_to(comeco) do
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'legado', liberado: true, gratis_desde: nil,
                                         preco: Autonomia::PrecosDosAgentes.padrao_de(chave))
    end
    expect(estado_em(comeco).situacao).to eq('liberado')

    plano.update!(liberado: false)
    expect(estado_em(sao_paulo.local(2026, 11, 9, 12))).to have_attributes(situacao: 'gratis', dias_restantes: 0)
    expect(estado_em(sao_paulo.local(2026, 11, 10, 12)).situacao).to eq('pausado')
  end

  it 'não procura agente: o começo da Prospecção é só o do plano' do
    expect(described_class.inicio(account, chave)).to be_nil
    expect(described_class.comeco_de(account, chave, nil)).to be_nil
  end
end
