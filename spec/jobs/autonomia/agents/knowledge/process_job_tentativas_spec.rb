require 'rails_helper'

# #3532 — o que o sistema resolve sozinho ele resolve sem pedir: falha passageira (site fora do ar, erro nosso) é lida de
# novo até 3 vezes; recusa do site, arquivo estragado e afins vão direto para a pessoa, com o motivo.
RSpec.describe Autonomia::Agents::Knowledge::ProcessJob do
  include ActiveJob::TestHelper

  RSpec::Matchers.define_negated_matcher :not_have_enqueued_job, :have_enqueued_job

  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: 'https://loja.com.br',
                                      status: :pending)
  end
  let(:ingestor) { instance_double(Autonomia::Agents::Knowledge::Ingestor) }

  before { allow(Autonomia::Agents::Knowledge::Ingestor).to receive(:new).and_return(ingestor) }

  def falhar_com(erro)
    allow(ingestor).to receive(:perform)
      .and_raise(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, erro)
  end

  it 'tries a site that is down again later, and the material keeps being read' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }
      .to have_enqueued_job(described_class).with(source.id, token, 2, 1)

    source.reload
    expect(source).to be_processing
    expect(source.metadata[Autonomia::Agents::Source::PROGRESSO]).to eq('tentativa' => 2)
  end

  it 'after the third reading, marks the failure and schedules one more reading by itself an hour later' do
    falhar_com('http_error: 503 Service Unavailable')
    token = source.begin_ingestion!

    freeze_time do
      expect { described_class.perform_now(source.id, token, 3) }
        .to have_enqueued_job(Autonomia::Agents::Knowledge::IngestJob).with(source.id, token).at(1.hour.from_now)
        .and(not_have_enqueued_job(described_class))

      source.reload
      expect(source).to be_failed
      expect(source.error).to eq('http_error: 503 Service Unavailable')
      expect(source.metadata).not_to have_key(Autonomia::Agents::Source::PROGRESSO)
      expect(source.nova_leitura_em).to eq(1.hour.from_now.change(usec: 0))
    end
  end

  it 'leaves the failure to the person after the last round' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token, 3, described_class::ULTIMA_RODADA) }
      .not_to have_enqueued_job(Autonomia::Agents::Knowledge::IngestJob)
    expect(source.reload).to be_failed
    expect(source.nova_leitura_em).to be_nil
  end

  it 'reads again in the last round only if nobody touched the material in the meantime' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!
    described_class.perform_now(source.id, token, 3)

    expect { Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id, token) }
      .to have_enqueued_job(described_class).with(source.id, anything, 1, described_class::ULTIMA_RODADA)
    expect(source.reload).to be_processing
    expect(source.metadata).not_to have_key(Autonomia::Agents::Source::NOVA_LEITURA_EM)

    expect { Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id, token) }.not_to have_enqueued_job(described_class)
  end

  # Review final: a releitura sozinha não atropela o "Ler de novo" da pessoa que chegou entre a busca e o começo.
  it 'never overwrites a newer reading the person asked for in the meantime' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!
    described_class.perform_now(source.id, token, 3)
    velha = Autonomia::Agents::Source.find(source.id) # o job achou o material ainda falho
    token_da_pessoa = Autonomia::Agents::Source.find(source.id).begin_ingestion!
    scope = instance_double(ActiveRecord::Relation, find_by: velha)
    allow(Autonomia::Agents::Source).to receive(:for_kept_agents).and_return(scope)

    expect { Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id, token) }.not_to have_enqueued_job(described_class)
    expect(source.reload.sync_token).to eq(token_da_pessoa)
  end

  # Revisão final (o sentido inverso): o "Ler de novo" começa com o objeto carregado ainda lendo, depois de a releitura
  # sozinha aceitar. A falha da leitura da pessoa devolve o parecer aceito, não o velho.
  it 'keeps the accepted verdict when a reading started with a stale object fails' do
    token = source.begin_ingestion!
    velha = Autonomia::Agents::Source.find(source.id) # carregada ainda `processing`
    source.mark_ready!(token, chunk_count: 2)
    source.mark_reviewed!(token, review_status: 'accepted', review_summary: 'Tabela de preços', quality_score: 90)

    token_da_pessoa = velha.begin_ingestion!
    expect(source.reload.metadata.dig('prev_review', 'review_status')).to eq('accepted')

    source.mark_failed!(token_da_pessoa, 'fetch_failed: total_timeout_error')
    expect(source.reload).to have_attributes(review_status: 'accepted', review_summary: 'Tabela de preços')
  end

  it 'keeps the round through the tries of the last round, so it never schedules another reading' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token, 1, described_class::ULTIMA_RODADA) }
      .to have_enqueued_job(described_class).with(source.id, token, 2, described_class::ULTIMA_RODADA)
  end

  it 'reads again by itself only once per failure, from the first reading to the end' do
    falhar_com('fetch_failed: total_timeout_error')
    perform_enqueued_jobs(except: Autonomia::Agents::Knowledge::IngestJob) do
      Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id)
    end
    expect(source.reload).to be_failed
    expect(enqueued_jobs.count { |job| job[:job] == Autonomia::Agents::Knowledge::IngestJob }).to eq(1)

    clear_enqueued_jobs
    perform_enqueued_jobs(except: Autonomia::Agents::Knowledge::IngestJob) do
      Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id, source.sync_token)
    end
    expect(source.reload).to be_failed
    expect(enqueued_jobs.map { |job| job[:job] }).not_to include(Autonomia::Agents::Knowledge::IngestJob)
    expect(source.nova_leitura_em).to be_nil
  end

  it 'does not read again when the person took the material out' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!
    described_class.perform_now(source.id, token, 3)
    source.destroy!

    expect { Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id, token) }.not_to have_enqueued_job(described_class)
  end

  it 'does not read again when the person sent the same material again' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!
    described_class.perform_now(source.id, token, 3)
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: source.reference,
                                      status: :pending)

    expect { Autonomia::Agents::Knowledge::IngestJob.perform_now(source.id, token) }.not_to have_enqueued_job(described_class)
    expect(source.reload).to be_failed
  end

  it 'does not try again when the site refuses the reading' do
    falhar_com('http_error: 403 Forbidden')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job(described_class)
    expect(source.reload).to be_failed
  end

  it 'tries again when the embeddings provider is down, a failure on our side that passes by itself' do
    allow(ingestor).to receive(:perform).and_raise(Autonomia::Agents::EmbeddingService::Passageira, 'provedor')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }
      .to have_enqueued_job(described_class).with(source.id, token, 2, 1)
    expect(source.reload).to be_processing
  end

  it 'does not try again on a wrong AI key, which only the person can fix' do
    allow(ingestor).to receive(:perform).and_raise(Autonomia::Agents::EmbeddingService::EmbeddingError, 'ai_not_configured')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job
    expect(source.reload).to be_failed
  end

  it 'does not try again on an unknown error, so a bug never turns into paid readings' do
    allow(ingestor).to receive(:perform).and_raise(NoMethodError, 'quebrou')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job
    source.reload
    expect(source).to be_failed
    expect(source.error).to eq('ingestion_error')
  end

  it 'keeps Lia as before: the failure goes straight to the person' do
    agent.update_columns(agent_type: 'insurance_quote') # rubocop:disable Rails/SkipsModelValidations
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job
    expect(source.reload).to be_failed
  end

  it 'keeps the hired agents as before: the failure goes straight to the person' do
    agent.update_columns(config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } }) # rubocop:disable Rails/SkipsModelValidations
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job
    expect(source.reload).to be_failed
  end

  it 'gives back the material that was already accepted right away, instead of hiding it during the tries' do
    source.update_columns(status: Autonomia::Agents::Source.statuses[:ready], # rubocop:disable Rails/SkipsModelValidations
                          review_status: 'accepted')
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }.not_to have_enqueued_job
    expect(source.reload.review_status).to eq('accepted')
  end

  # A leitura vai bem e a revisão termina sem parecer (a IA estava fora). Devolve o token da leitura.
  def leitura_boa!(ocr:)
    allow(ingestor).to receive(:perform).and_return(3)
    allow(Autonomia::Agents::Knowledge::Ingestor).to receive(:new) do |source:, **|
      source.leitura_de_imagem = true if ocr
      ingestor
    end
    allow(Autonomia::Agents::Knowledge::ResumoPorSecao).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Knowledge::ResumoPorSecao, resumir!: nil))
  end

  def revisao_sem_parecer!(ocr: false)
    leitura_boa!(ocr: ocr)
    revisor = instance_double(Autonomia::Agents::Knowledge::Reviewer)
    allow(Autonomia::Agents::Knowledge::Reviewer).to receive(:new).and_return(revisor)
    allow(Autonomia::Agents::Knowledge::Reviewer).to receive(:recompute_overall!)
    token = source.begin_ingestion!
    allow(revisor).to receive(:review_source!) { source.mark_reviewed!(token, review_status: 'needs_review') }
    token
  end

  it 'does not check again by itself a PDF read by OCR (the check an hour later would not know it)' do
    token = revisao_sem_parecer!(ocr: true)

    expect { described_class.perform_now(source.id, token) }
      .not_to have_enqueued_job(Autonomia::Agents::Knowledge::ConferirDeNovoJob)
    expect(Autonomia::Agents::Material::Motivo.de(source.reload)).to eq('revisao_incompleta')
  end

  it 'checks again by itself an hour later when the AI was out during the review' do
    token = revisao_sem_parecer!

    freeze_time do
      expect { described_class.perform_now(source.id, token) }
        .to have_enqueued_job(Autonomia::Agents::Knowledge::ConferirDeNovoJob).with(source.id, token).at(1.hour.from_now)
      expect(source.reload.nova_leitura_em).to eq(1.hour.from_now.change(usec: 0))
    end
  end

  it 'does nothing on a scheduled try when the material was read again in the meantime' do
    falhar_com('fetch_failed: total_timeout_error')
    token = source.begin_ingestion!
    source.begin_ingestion!

    expect { described_class.perform_now(source.id, token, 2) }.not_to have_enqueued_job(described_class)
    expect(ingestor).not_to have_received(:perform)
  end

  # #3543 — a página do site que não abriu é tentada de novo sozinha, na hora que a leitura marcou.
  it 'schedules the retry of the site pages that did not open' do
    quando = 10.minutes.from_now.change(usec: 0)
    revisor = instance_double(Autonomia::Agents::Knowledge::Reviewer, review_source!: true)
    allow(Autonomia::Agents::Knowledge::Reviewer).to receive_messages(new: revisor, recompute_overall!: true)
    allow(Autonomia::Agents::Knowledge::Ingestor).to receive(:new) do |source:, **|
      allow(ingestor).to receive(:perform) do
        source.site = { 'caiu' => [{ 'url' => 'https://loja.com.br/contato' }], 'nova_tentativa_em' => quando.iso8601 }
        1
      end
      ingestor
    end
    token = source.begin_ingestion!

    expect { described_class.perform_now(source.id, token) }
      .to have_enqueued_job(Autonomia::Agents::Knowledge::NovaTentativaDoSiteJob).with(source.id, token).at(quando)
    expect(source.reload.metadata.dig('site', 'nova_tentativa_em')).to eq(quando.iso8601)
  end
end
