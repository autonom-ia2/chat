require 'rails_helper'

# Quais seguros a página "Meus seguros" mostra (#4145), e o telefone da assistência. Os dados são fictícios.
RSpec.describe Carteira::MeusSeguros::Seguros, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:marina) { create(:contact, account: account) }
  let(:hoje) { Carteira::Selo.hoje(account) }

  def na_tela
    seguros = described_class.new(marina)
    seguros.na_tela(seguros.da_ficha)
  end

  it 'mostra o que vale, o que vai valer e o que venceu há pouco, nesta ordem' do
    venceu = criar_apolice(marina, fim_vigencia: hoje - 5)
    vai_valer = criar_apolice(marina, inicio_vigencia: hoje + 10, fim_vigencia: hoje + 375)
    vale = criar_apolice(marina, inicio_vigencia: hoje - 10, fim_vigencia: hoje)
    criar_apolice(marina, fim_vigencia: hoje - 61)
    criar_apolice(marina, cancelado_em: 1.day.ago)

    expect(na_tela.map { |linha| linha.values_at(:id, :situacao) })
      .to eq([[vale.id, 'vale'], [vai_valer.id, 'vai_valer'], [venceu.id, 'venceu']])
  end

  it 'o que venceu e já foi trocado não aparece' do
    antiga = criar_apolice(marina, fim_vigencia: hoje - 5)
    nova = criar_apolice(marina, apolice_anterior_id: antiga.id)
    expect(na_tela.pluck(:id)).to eq([nova.id])
  end

  it 'o que ainda vale e já foi renovado diz isso, e a tela não pede para renovar de novo' do
    atual = criar_apolice(marina, fim_vigencia: hoje + 12)
    nova = criar_apolice(marina, inicio_vigencia: hoje + 12, fim_vigencia: hoje + 377, apolice_anterior_id: atual.id)
    marcada = criar_apolice(marina, fim_vigencia: hoje + 20, renovado_em: Time.current)
    expect(na_tela.to_h { |linha| linha.values_at(:id, :renovado) }).to eq(atual.id => true, marcada.id => true, nova.id => false)
  end

  # Um ponto só para a tela e para o endereço direto do PDF: o que não aparece também não baixa (#4146).
  describe 'o PDF' do
    let(:carro) { guardar_pdf_na(criar_apolice(marina, dono_documento: '10020030088'), conteudo: '%PDF-1 do carro') }
    let(:lidas) { { 'linhas' => [], 'pagamento' => {} } }

    def leitura(guardado) = Carteira::Coberturas.gravar(carro, coberturas: guardado, coberturas_do_pdf: carro.pdf.blob_id)

    # -> aparece na tela e baixa; levanta se um diz uma coisa e o outro, outra.
    def sai?
      seguros = described_class.new(marina)
      na_pagina = na_tela.find { |linha| linha[:id] == carro.id }[:temPdf]
      expect(seguros.com_pdf(seguros.da_ficha, carro.id)).to eq(na_pagina ? carro : nil)
      na_pagina
    end

    def o_mesmo_arquivo_no_seguro_de_outra_pessoa
      guardar_pdf_na(criar_apolice(create(:contact, account: account), dono_documento: '40050060007'), conteudo: '%PDF-1 do carro')
    end

    it 'não sai o diferente do cadastro nem o que a leitura não confirmou que é só dele; o confirmado sai' do
      leitura({ **lidas, 'diferente' => { 'caso' => 'outro' } })
      expect(sai?).to be(false)
      leitura(lidas)
      expect(sai?).to be(false)
      leitura({ **lidas, 'so_dele' => true })
      expect(sai?).to be(true)
    end

    it 'o mesmo arquivo no seguro de outro CPF não sai: nem confirmado, nem lido antes desta conferência, nem sem leitura' do
      guardados = [{ **lidas, 'so_dele' => true }, { 'linhas' => [] }, nil]
      expect(guardados.map { |guardado| leitura(guardado) && sai? }).to eq([true, true, true])

      o_mesmo_arquivo_no_seguro_de_outra_pessoa
      expect(guardados.map { |guardado| leitura(guardado) && sai? }).to eq([false, false, false])
    end

    describe 'na conta com a leitura' do
      before { allow(Carteira::Coberturas).to receive(:liberada?).and_return(true) }

      it 'o que chegou agora passa na frente e só sai quando ela termina, também no meio dela e no conferido pela corretora' do
        carro.update!(Carteira::Coberturas.conferido(carro.pdf.blob_id, { 'usar' => 'certo' }))
        expect { expect(na_tela.sole).to include(temPdf: false, lendo: true) }.to have_enqueued_job(Carteira::LerCoberturasJob).once
        expect { expect(sai?).to be(false) }.not_to(change { carro.reload.coberturas_pedidas_em })

        # As coberturas chegam antes, e só a segunda resposta diz se o arquivo é só dele.
        leitura({ 'linhas' => [] })
        expect(na_tela.sole).to include(temPdf: false, lendo: true)
        leitura({ **lidas, 'so_dele' => true })
        expect(na_tela.sole).to include(temPdf: true, lendo: false)
      end

      it 'a leitura lenta, que ainda não disse se o arquivo é só dele, não libera o PDF: a visita pede o resto' do
        leitura({ 'linhas' => [] })
        carro.update!(coberturas_pedidas_em: 11.minutes.ago)
        seguros = described_class.new(marina)
        expect { expect(seguros.com_pdf(seguros.da_ficha, carro.id)).to be_nil }.to have_enqueued_job(Carteira::LerCoberturasJob).once
        expect(na_tela.sole).to include(temPdf: false, lendo: true)
      end

      it 'a pedida há dias que está rodando agora também não libera, nem depois das falhas que param de pedir outra' do
        leitura({ 'linhas' => [] })
        carro.update!(coberturas_pedidas_em: 2.days.ago, coberturas_falhas: Carteira::Coberturas::INSISTE)
        dentro_da_leitura = nil
        allow(Carteira::Coberturas::Ler).to receive(:new).and_return(instance_double(Carteira::Coberturas::Ler).tap do |ler|
          allow(ler).to receive(:call) { dentro_da_leitura = [sai?, na_tela.sole[:lendo]] }
        end)
        Carteira::LerCoberturasJob.perform_now(carro.id, carro.pdf.blob_id)
        expect(dentro_da_leitura).to eq([false, true])
        expect(sai?).to be(true)
      end

      it 'a leitura que termina no meio do pedido, sem confirmar que é só dele, não libera' do
        leitura({ 'linhas' => [] })
        carro.update!(coberturas_pedidas_em: 2.days.ago)
        trava = instance_double(Redis::LockManager)
        allow(Redis::LockManager).to receive(:new).and_return(trava)
        allow(trava).to receive(:locked?) { leitura(lidas) && false }
        seguros = described_class.new(marina)
        expect(seguros.com_pdf(seguros.da_ficha, carro.id)).to be_nil
        expect(trava).to have_received(:locked?).once
      end

      it 'a leitura que solta a trava enquanto a tela é montada: sem o PDF, a página ainda sabe que ele vem' do
        leitura({ 'linhas' => [] })
        carro.update!(coberturas_pedidas_em: 2.days.ago)
        allow(Redis::LockManager).to receive(:new).and_return(instance_double(Redis::LockManager).tap do |trava|
          allow(trava).to receive(:locked?).and_return(true, false)
        end)
        expect(na_tela.sole).to include(temPdf: false, lendo: true)
      end

      it 'o lido antes desta conferência sai, e a visita não paga outra leitura' do
        leitura({ 'linhas' => [] })
        carro.update!(coberturas_pedidas_em: 2.days.ago)
        expect { expect(sai?).to be(true) }.not_to have_enqueued_job(Carteira::LerCoberturasJob)
      end

      it 'se a leitura desistiu, vale o que a corretora guardou, e a visita não pede outra; o repetido em outro CPF, não' do
        carro
        expect { na_tela }.to have_enqueued_job(Carteira::LerCoberturasJob).once
        Carteira::Coberturas.desistiu!(carro.reload)
        expect { expect(sai?).to be(true) }.not_to have_enqueued_job(Carteira::LerCoberturasJob)
        o_mesmo_arquivo_no_seguro_de_outra_pessoa
        expect(sai?).to be(false)
      end

      it 'o trocado com a página já aberta também espera: o toque no botão não entrega o que ninguém conferiu' do
        carro.update!(inicio_vigencia: hoje - 366, fim_vigencia: hoje - 1)
        leitura({ **lidas, 'so_dele' => true })
        expect(sai?).to be(true)

        guardar_pdf_na(carro.reload, conteudo: '%PDF-1 trocado')
        seguros = described_class.new(marina)
        expect { expect(seguros.com_pdf(seguros.da_ficha, carro.id)).to be_nil }.to have_enqueued_job(Carteira::LerCoberturasJob).once
      end
    end
  end

  it 'não mostra o que chegou só pelo e-mail' do
    allow(Carteira::SoPeloEmail).to receive(:fora_dos, &:none)
    criar_apolice(marina)
    expect(na_tela).to be_empty
    expect(described_class.new(marina).vazio?).to be(true)
  end

  describe 'o telefone da assistência' do
    let(:carro) { guardar_pdf_na(criar_apolice(marina, tipo: 'auto')) }

    def telefones(*linhas)
      carro.reload.update!(coberturas: { 'linhas' => linhas }, coberturas_do_pdf: carro.pdf.blob_id)
      na_tela.sole[:assistencia]
    end

    def linha(nome, telefone, **mais) = { 'nome' => nome, 'contratada' => true, 'telefone' => telefone, **mais.stringify_keys }

    it 'é o da apólice, um por número com o nome de cada cobertura, e nenhum quando ela não diz' do
      carro
      expect(na_tela.sole[:assistencia]).to eq([])

      lidos = telefones(linha('Vidros', '0800 000 0012'), linha('Carro reserva', '0800 000 0099', contratada: false),
                        linha('Assistência 24 horas', '4004-0001/0800 000 0004'), linha('Chaveiro', '0800-000-0004'))
      expect(lidos.map { |item| item.values_at(:nome, :telefone) })
        .to eq([['Assistência 24 horas, Chaveiro', '0800 000 0004'], ['Vidros', '0800 000 0012'], ['Assistência 24 horas', '4004-0001']])
    end

    it 'separa o número do que a apólice escreve em volta, e não liga para o que não tem forma de telefone' do
      {
        '0800 000 0004 (24 horas)' => ['0800 000 0004'], '4004-0001 24h' => ['4004-0001'], '24 horas: 0800 000 0004' => ['0800 000 0004'],
        '4004 0001 ou 0800 000 0004, opção 2' => ['4004 0001', '0800 000 0004'], '+55 (11) 3000-0004' => ['+55 (11) 3000-0004'],
        '(11) 3000-0004 / (11) 90000-0004' => ['(11) 3000-0004', '(11) 90000-0004'], 'ver o manual, página 12' => [],
        '0800 000 0004 – 0800 000 0012' => ['0800 000 0004', '0800 000 0012'], '(11) - 3000-0004' => ['(11) - 3000-0004'],
        '3333-4444 – (11) 3000-0004' => ['3333-4444', '(11) 3000-0004'], '3333-4444 (11) 3000-0004' => ['3333-4444', '(11) 3000-0004'],
        '3333-4444 11 3000-0004' => ['3333-4444', '11 3000-0004'], '3344-3110 24h' => ['3344-3110'], '0800 0000 004' => ['0800 0000 004']
      }.each { |escrito, esperado| expect(telefones(linha('Guincho', escrito)).pluck(:telefone)).to match_array(esperado) }
    end

    it 'não corta a lista de coberturas do mesmo número: a que falta pode ser a que a pessoa procura' do
      nomes = ['Vidros laterais', 'Para-brisa', 'Faróis', 'Lanternas', 'Retrovisores', 'Carro reserva', 'Chaveiro', 'Guincho']
      expect(telefones(*nomes.map { |nome| linha(nome, '0800 000 0004') }).sole[:nome]).to eq(nomes.join(', '))
    end

    it 'o principal é o que a leitura marcou, e não o que se chama assistência; sem a marca, nenhum é' do
      linhas = [linha('Assistência residencial', '0800 000 0011'), linha('Vidros', '0800 000 0012'), linha('Guincho', '0800 000 0004')]
      expect(telefones(*linhas).pluck(:principal)).to eq([false, false, false])

      linhas.last['socorro'] = true
      expect(telefones(*linhas).select { |item| item[:principal] }.pluck(:nome)).to eq(['Guincho'])
    end
  end
end
