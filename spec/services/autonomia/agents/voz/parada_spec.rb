require 'rails_helper'

# #3530 — a OpenAI recusou a saudação: a agente fica "parada" até uma saudação dar certo ou o prazo passar.
describe Autonomia::Agents::Voz::Parada do
  after { described_class.limpar(1) }

  it 'reconhece falta de crédito e chave recusada pelo erro da Realtime' do
    expect(described_class.motivo_do_erro({ 'code' => 'insufficient_quota' })).to eq('sem_credito')
    expect(described_class.motivo_do_erro({ 'type' => 'credit_balance_exhausted' })).to eq('sem_credito')
    expect(described_class.motivo_do_erro({ 'code' => 'invalid_api_key' })).to eq('chave_invalida')
  end

  it 'erro passageiro da OpenAI não para a agente' do
    expect(described_class.motivo_do_erro({ 'code' => 'server_error' })).to be_nil
    expect(described_class.motivo_do_erro(nil)).to be_nil
  end

  it 'guarda o motivo da conta até limpar' do
    described_class.marcar(1, 'sem_credito')
    expect(described_class.motivo(1)).to eq('sem_credito')

    described_class.limpar(1)
    expect(described_class.motivo(1)).to be_nil
  end

  it 'a chave salva depois da marca apaga a parada' do
    account = create(:account)
    stub_request(:get, 'https://api.openai.com/v1/models').to_return(status: 200, body: '{}')
    described_class.marcar(account.id, 'sem_credito')
    travel(1.minute) do
      create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
    end

    expect(described_class.motivo(account.id)).to be_nil
  ensure
    described_class.limpar(account.id)
  end

  it 'a chave trocada no mesmo segundo da falha, depois dela, já apaga a parada' do
    account = create(:account)
    stub_request(:get, 'https://api.openai.com/v1/models').to_return(status: 200, body: '{}')
    hook = create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' })
    falha = Time.zone.at(1_800_000_000.2)
    Redis::Alfred.setex(described_class.chave(account.id), "sem_credito:#{falha.to_f}", 1.hour.to_i)
    hook.update_column(:updated_at, falha + 0.5) # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.motivo(account.id)).to be_nil
  ensure
    described_class.limpar(account.id)
  end
end
