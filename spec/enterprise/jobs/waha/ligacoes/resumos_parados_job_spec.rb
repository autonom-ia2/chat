require 'rails_helper'

RSpec.describe Waha::Ligacoes::ResumosParadosJob do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  def ligacao(gravacao: 'pronta', resumo: nil, criada: 1.day.ago)
    meta = { 'gravacao' => { 'estado' => gravacao } }
    meta['resumo'] = { 'estado' => resumo, 'em' => Time.current.to_i } if resumo
    create(:call, conversation: conversation, provider: :waha, status: 'completed', meta: meta, created_at: criada)
  end

  it 'refaz o resumo das ligações gravadas dos últimos 7 dias que ainda não têm' do
    sem_resumo = ligacao
    sem_chave = ligacao(resumo: 'sem_chave')
    parcial_que_nao_deu = ligacao(gravacao: 'parcial', resumo: 'nao_deu')
    ligacao(resumo: 'pronto')
    ligacao(resumo: 'fazendo')
    presa_fazendo = ligacao(resumo: 'fazendo')
    presa_fazendo.update!(meta: presa_fazendo.meta.deep_merge('resumo' => { 'em' => 1.hour.ago.to_i }))
    ligacao(gravacao: 'nao_gravada')
    ligacao(criada: 8.days.ago)
    create(:call, conversation: create(:conversation), provider: :waha, status: 'completed', meta: { 'gravacao' => { 'estado' => 'pronta' } })

    described_class.perform_now(account.id)

    enfileiradas = ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == Waha::Ligacoes::ResumoJob }
    expect(enfileiradas.map { |job| job[:args].first }).to contain_exactly(sem_resumo.id, sem_chave.id, parcial_que_nao_deu.id, presa_fazendo.id)
  end

  # #3606 (P6): a ligação da agente de IA se resume pelas falas, sem gravação.
  it 'refaz também o resumo da ligação da agente de IA sem gravação, pelas falas' do
    falas = [{ 'lado' => 'cliente', 'texto' => 'Quero cotar', 't' => 1 }]
    da_ia = create(:call, conversation: conversation, provider: :waha, status: 'completed',
                          meta: { 'agente_ia' => 7, 'falas_ao_vivo' => falas, 'resumo' => { 'estado' => 'sem_chave' } })
    create(:call, conversation: conversation, provider: :waha, status: 'completed', meta: { 'agente_ia' => 7 })
    # Ainda em curso: o resumo sai no fim, com a ligação inteira.
    create(:call, conversation: conversation, provider: :waha, status: 'in_progress', meta: { 'agente_ia' => 7, 'falas_ao_vivo' => falas })

    described_class.perform_now(account.id)

    enfileiradas = ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == Waha::Ligacoes::ResumoJob }
    expect(enfileiradas.map { |job| job[:args].first }).to contain_exactly(da_ia.id)
  end

  # #3759: a da API oficial que a agente atendeu pela porta também; a do Twilio, nunca.
  it 'refaz o resumo da ligação da API oficial que a agente de IA atendeu pela porta' do
    falas = [{ 'lado' => 'cliente', 'texto' => 'Quero cotar', 't' => 1 }]
    meta = { 'agente_ia' => 7, 'falas_ao_vivo' => falas, 'resumo' => { 'estado' => 'sem_chave' } }
    da_porta = create(:call, conversation: conversation, provider: :whatsapp, status: 'completed', meta: meta)
    create(:call, conversation: conversation, provider: :twilio, status: 'completed', meta: meta)

    described_class.perform_now(account.id)

    enfileiradas = ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == Waha::Ligacoes::ResumoJob }
    expect(enfileiradas.map { |job| job[:args].first }).to contain_exactly(da_porta.id)
  end
end
