require 'rails_helper'

# #3273 (T11, correção 1): o PDF da cotação de auto como cartão "antes da fala". Sai só o PDF da gravação do cartão, que
# tem de ser a do último PUT e a do PDF guardado. PDF fictício, sem dado pessoal.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Justos', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
  end
  let(:marca) { Autonomia::Agents::Tools::EntregaDeArquivo.marca(run_id: nil, finalidade: described_class::FINALIDADE) }
  let(:cotacao) do
    Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversa, agent: agent, quote_id: 'q-teste',
                                             chave_do_pedido: 'chave-teste', pdf: { 'blob_id' => blob.id, 'gravacao' => 3 },
                                             gravado: { 'chave' => 'completo', 'gravacao' => 3 })
  end
  let(:blob) { novo_blob }
  let(:atributos) { { 'autonomia_agent_id' => agent.id, 'autonomia_cartao_token' => 'mensagem:1:cartao:cotacao_auto:1:3' } }

  def novo_blob(metadata: marca, criado_ha: nil)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4\n%%EOF\n"), filename: 'cotacao-seguro-auto.pdf',
                                           content_type: 'application/pdf', identify: false, metadata: metadata)
                       .tap { |novo| novo.update!(created_at: criado_ha.ago) if criado_ha }
  end

  def entrega(conversation: conversa)
    described_class.new(conversation: conversation, cotacao: cotacao, sender_id: agent_bot.id, atributos: atributos)
  end

  it 'o cartão: o tipo, a cotação com a gravação do PDF, sem formato, antes da fala' do
    cartao = described_class.cartao(cotacao)

    expect(cartao).to eq('tipo' => 'cotacao_auto', 'chave' => "#{cotacao.id}:3", 'rich_message' => nil, 'posicao' => 'antes')
    expect(described_class.cartao?(cartao)).to be(true)
    expect(described_class.cartao?({ 'tipo' => 'comparativo_viagem' })).to be(false)
    expect(described_class.cotacao_do(cartao, conversa)).to eq(cotacao)
    expect(described_class.cotacao_do(cartao, create(:conversation, account: account, inbox: inbox))).to be_nil
  end

  describe '.motivo_para_nao_postar' do
    it 'o cartão da gravação do PDF guardado pode sair' do
      expect(described_class.motivo_para_nao_postar(described_class.cartao(cotacao), conversa)).to be_nil
    end

    it 'cartão com gravacao antiga não posta (plano_mudou)' do
      cartao = described_class.cartao(cotacao)
      cotacao.update!(gravado: { 'chave' => 'basico', 'gravacao' => 4 }, pdf: { 'blob_id' => novo_blob.id, 'gravacao' => 4 })

      expect(described_class.motivo_para_nao_postar(cartao, conversa)).to eq('plano_mudou')
    end

    # R-T11-2: cotar g1 (com PDF) e escolher g2 no mesmo turno, com o PDF de g2 falhando. O PDF de g1 não pode sair.
    it 'outro plano gravado sem PDF novo: o PDF guardado não vale mais (plano_mudou)' do
      cartao = described_class.cartao(cotacao)
      cotacao.update!(gravado: { 'chave' => 'basico', 'gravacao' => 4 })

      expect(described_class.motivo_para_nao_postar(cartao, conversa)).to eq('plano_mudou')
    end

    it 'cotação apagada ou de outra conversa: cotacao_sumiu' do
      cartao = described_class.cartao(cotacao)

      expect(described_class.motivo_para_nao_postar(cartao, create(:conversation, account: account, inbox: inbox))).to eq('cotacao_sumiu')
      cotacao.destroy!
      expect(described_class.motivo_para_nao_postar(cartao, conversa)).to eq('cotacao_sumiu')
    end

    it 'blob apagado: pdf_sumiu' do
      cartao = described_class.cartao(cotacao)
      blob.purge

      expect(described_class.motivo_para_nao_postar(cartao, conversa)).to eq('pdf_sumiu')
    end
  end

  describe '#postar!' do
    it 'anexo sem texto, com o agente, o token e a cotação; pública sem responsável' do
      mensagem = entrega.postar!

      expect(mensagem.content).to be_nil
      expect(mensagem.private).to be(false)
      expect(mensagem.attachments.sole.file.blob).to eq(blob)
      gravados = { described_class::CHAVE => cotacao.id, described_class::CHAVE_DO_BLOB => blob.id, described_class::CHAVE_DA_GRAVACAO => 3 }
      expect(mensagem.content_attributes).to include(atributos.merge(gravados))
    end

    it 'com responsável na conversa vira nota privada' do
      conversa.update!(assignee: create(:user, account: account))

      expect(entrega.postar!.private).to be(true)
    end
  end

  describe '.blobs_sem_mensagem' do
    it 'só os blobs da finalidade dele, sem anexo e mais velhos que o corte' do
      velho = novo_blob(criado_ha: 31.minutes)
      novo_blob(criado_ha: 10.minutes)
      anexado = novo_blob(criado_ha: 31.minutes)
      entrega.criar(anexado)
      novo_blob(criado_ha: 31.minutes, metadata: Autonomia::Agents::Tools::EntregaDeArquivo.marca(run_id: nil, finalidade: 'voucher_do_turno'))

      expect(described_class.blobs_sem_mensagem(antes_de: 30.minutes.ago, limite: 10)).to contain_exactly(velho)
    end
  end

  # R-T11-4: o contrato com o T12 e o T13, que marcam o cartão de novo quando o PDF da gravação atual não saiu.
  describe '.saiu?' do
    it 'o PDF da gravação atual postado: true' do
      entrega.postar!

      expect(described_class.saiu?(cotacao)).to be(true)
    end

    it 'nada postado, ou postado e falhou no canal: false' do
      expect(described_class.saiu?(cotacao)).to be(false)

      entrega.postar!.update!(status: :failed)
      expect(described_class.saiu?(cotacao)).to be(false)
    end

    # T11 correção 3: escolher g3 (PDF entregue) e gerar a proposta do mesmo plano em g4, sem PDF novo. A `Gravacao` mantém
    # o blob com a gravação nova; o PDF entregue é o mesmo documento e não pode sair de novo.
    it 'mesmo plano regravado sem PDF novo (o blob fica): true' do
      entrega.postar!
      cotacao.update!(gravado: { 'chave' => 'completo', 'gravacao' => 4 }, pdf: { 'blob_id' => blob.id, 'gravacao' => 4 })

      expect(described_class.saiu?(cotacao)).to be(true)
    end

    it 'outro plano gravado com PDF novo (outro blob): false' do
      entrega.postar!
      cotacao.update!(gravado: { 'chave' => 'basico', 'gravacao' => 4 }, pdf: { 'blob_id' => novo_blob.id, 'gravacao' => 4 })

      expect(described_class.saiu?(cotacao)).to be(false)
    end

    it 'sem PDF guardado (a última gravação não baixou o PDF): false' do
      entrega.postar!
      cotacao.update!(gravado: { 'chave' => 'basico', 'gravacao' => 4 }, pdf: {})

      expect(described_class.saiu?(cotacao)).to be(false)
    end

    # Requisito do T11 aprovado (aplicado no T12): com responsável na conversa o PDF vira nota privada, que nunca chega ao
    # cliente. A repetição da cotação tem de marcar o cartão de novo, e não responder "já enviado".
    it 'postado como nota privada (conversa com responsável): false' do
      conversa.update!(assignee: create(:user, account: account))

      expect(entrega.postar!.private).to be(true)
      expect(described_class.saiu?(cotacao)).to be(false)
    end
  end
end
