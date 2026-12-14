require 'rails_helper'

# #3532 — o código estável que a tela usa para escolher a frase e o passo de cada material.
RSpec.describe Autonomia::Agents::Material::Motivo do
  def fonte(**campos)
    Autonomia::Agents::Source.new({ kind: :knowledge, source_type: 'link', status: :failed, metadata: {} }.merge(campos))
  end

  describe 'a reading that failed' do
    {
      'blocked_url: blocked_host' => 'site_fechado',
      'blocked_url: host_not_found' => 'site_nao_existe',
      'blocked_url: invalid_url' => 'site_nao_existe',
      'http_error: 403 Forbidden' => 'site_fechado',
      'http_error: 429 Too Many Requests' => 'site_fechado',
      'http_error: 404 Not Found' => 'site_nao_existe',
      'http_error: 410 Gone' => 'site_nao_existe',
      'http_error: 503 Service Unavailable' => 'site_fora_do_ar',
      'fetch_failed: total_timeout_error' => 'site_fora_do_ar',
      'unsupported_type: image/png' => 'site_nao_e_pagina',
      'empty_extraction' => 'site_sem_texto',
      'too_large' => 'grande_demais',
      'ingestion_error' => 'erro_nosso',
      'Failed to create an embedding: timeout' => 'erro_nosso'
    }.each do |erro, motivo|
      it "turns the site error #{erro.inspect} into #{motivo}" do
        expect(described_class.de(fonte(error: erro))).to eq(motivo)
      end
    end

    {
      'empty_extraction' => 'arquivo_sem_texto',
      'docx_too_large' => 'grande_demais',
      'xlsx_too_large' => 'grande_demais',
      'pdf_parse_failed: header missing' => 'arquivo_estragado',
      'pdf_protegido' => 'pdf_protegido',
      'invalid_json: unexpected token' => 'arquivo_estragado',
      'unsupported_format: pdf_support_unavailable' => 'erro_nosso',
      'unsupported_format: unsupported_source_type: rar' => 'arquivo_estragado',
      'ia_sem_credito' => 'ia_sem_credito',
      'sem_credito_da_plataforma' => 'erro_nosso'
    }.each do |erro, motivo|
      it "turns the file error #{erro.inspect} into #{motivo}" do
        expect(described_class.de(fonte(source_type: 'pdf', error: erro))).to eq(motivo)
      end
    end

    it 'tells an empty Word or spreadsheet from a dark photo' do
      expect(described_class.de(fonte(source_type: 'docx', error: 'empty_extraction'))).to eq('arquivo_vazio')
      expect(described_class.de(fonte(source_type: 'foto', error: 'empty_extraction'))).to eq('arquivo_sem_texto')
    end

    # #3541 — o link que levou a um arquivo: o vazio é julgado pelo arquivo lido, não como "site sem texto".
    it 'judges an empty file reached through a link by the file it read' do
      expect(described_class.de(fonte(error: 'empty_extraction: pdf'))).to eq('arquivo_sem_texto')
      expect(described_class.de(fonte(error: 'empty_extraction: docx'))).to eq('arquivo_vazio')
      expect(described_class.de(fonte(error: 'empty_extraction: xlsx'))).to eq('arquivo_vazio')
    end

    it 'says the agent keeps the previous version when reading an accepted material again fails' do
      expect(described_class.de(fonte(error: 'fetch_failed: total_timeout_error', review_status: 'accepted'))).to eq('ficou_a_anterior')
    end
  end

  describe 'a material that was read' do
    it 'says the reviewer found little to use' do
      expect(described_class.de(fonte(status: :ready, review_status: 'needs_resend'))).to eq('pouco_para_usar')
    end

    # #3540 — a primeira parte de um Word cortado no meio de uma tabela segue o caminho de sempre do Revisor: se ficou
    # pouco ou ilegível, é "pouco para usar", sem estado novo; se ficou bom, nada a dizer além do cartão do que ficou de fora.
    it 'treats a file read in part like any other: the reviewer decides, with no new state' do
      em_parte = { 'paginas_de_fora' => { 'unidade' => 'parte' } }

      expect(described_class.de(fonte(status: :ready, source_type: 'docx', review_status: 'needs_resend', metadata: em_parte)))
        .to eq('pouco_para_usar')
      expect(described_class.de(fonte(status: :ready, source_type: 'docx', review_status: 'accepted', metadata: em_parte))).to be_nil
    end

    it 'keeps the problem of the check (bad reading, table without header)' do
      lida = fonte(status: :ready, review_status: 'needs_resend', metadata: { 'conferencia' => { 'problema' => 'ocr' } })

      expect(described_class.de(lida)).to eq('ocr')
    end

    it 'says a readable weak material covers little when the old rule (Lia, hired agents, before #3579) turned it down' do
      fraca = fonte(status: :ready, review_status: 'needs_resend', review_label: 'fraca', confidence: 'media',
                    metadata: { Autonomia::Agents::Source::RECOMENDACAO => 'aceitar' })

      expect(described_class.de(fraca)).to eq('cobre_pouco')
    end

    it 'does not say a material with low confidence is readable, even if the model said accept' do
      ilegivel = fonte(status: :ready, review_status: 'needs_resend', review_label: 'fraca', confidence: 'baixa',
                       metadata: { Autonomia::Agents::Source::RECOMENDACAO => 'aceitar' })

      expect(described_class.de(ilegivel)).to eq('pouco_para_usar')
    end

    it 'warns when a weak material was accepted' do
      expect(described_class.de(fonte(status: :ready, review_status: 'accepted', review_label: 'fraca'))).to eq('aceito_com_aviso')
    end

    it 'says nothing for a good material or one still being read' do
      expect(described_class.de(fonte(status: :ready, review_status: 'accepted', review_label: 'boa'))).to be_nil
      expect(described_class.de(fonte(status: :processing))).to be_nil
    end

    it 'treats a review stuck beyond the ceiling (the worker died) as unfinished' do
      parada = fonte(status: :ready, review_status: 'needs_review', reviewed_at: nil, updated_at: 1.hour.ago)
      lendo = fonte(status: :ready, review_status: 'needs_review', reviewed_at: nil, updated_at: Time.current)

      expect(described_class.de(parada)).to eq('revisao_incompleta')
      expect(described_class.de(lendo)).to be_nil
    end

    it 'treats a review that ended without an answer as our problem' do
      expect(described_class.de(fonte(status: :ready, review_status: 'needs_review', reviewed_at: Time.current))).to eq('revisao_incompleta')
    end
  end
end
