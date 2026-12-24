require 'rails_helper'

# #4146 — o PDF da apólice só sai para quem é dele, uma vez, e tudo é conferido de novo na hora de postar
# (`Operate::CartoesAntesDaFala`). Os dados são fictícios.
RSpec.describe Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:contato) { create(:contact, account: account, phone_number: '+5511900000031') }
  let(:conversa) do
    create(:conversation, account: account, inbox: canal.inbox, contact: contato, assignee: nil,
                          contact_inbox: create(:contact_inbox, contact: contato, inbox: canal.inbox, source_id: '5511900000031'))
  end
  let(:robo) { create(:agent_bot, account: account) }
  let(:apolice) { com_pdf(create(:carteira_apolice, account: account, contact: contato, dono_documento: '10020030088')) }

  def com_pdf(uma)
    guardar_pdf_na(uma)
    uma.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => {}, 'so_dele' => true },
                coberturas_do_pdf: uma.pdf.blob_id)
    uma
  end

  def motivo(cartao = described_class.cartao(apolice)) = described_class.motivo_para_nao_postar(cartao, conversa)

  def postar(cartao, token, msg: 1)
    Autonomia::Agents::Operate::CartoesAntesDaFala.postar!(conversation: conversa, cartoes: [cartao.merge('token' => token)], sender_id: robo.id,
                                                           agent_id: 1, msg: msg)
  end

  def enviados = conversa.messages.reload.where(sender_type: 'AgentBot')

  it 'manda o arquivo guardado no seguro, sem texto, e não repete no mesmo turno nem no pedido logo em seguida' do
    cartao = described_class.cartao(apolice)
    2.times { postar(cartao, 'turno-1') }
    postar(cartao, 'turno-2')

    expect(enviados.sole).to have_attributes(content: nil, private: false)
    expect(enviados.sole.attachments.sole.file.blob).to eq(apolice.pdf.blob)
    expect(motivo).to eq('ja_saiu')
  end

  it 'manda de novo quando ele diz que não chegou, quando o envio falhou e depois de um tempo' do
    postar(described_class.cartao(apolice), 'turno-1')
    postar(described_class.cartao(apolice, de_novo: true), 'turno-2')
    expect(enviados.count).to eq(2)

    enviados.find_each { |mensagem| mensagem.update!(status: :failed) }
    expect(motivo).to be_nil
    enviados.find_each { |mensagem| mensagem.update!(status: :sent) }
    expect(motivo).to eq('ja_saiu')
    travel(described_class::HA_POUCO + 1.minute) { expect(motivo).to be_nil }
  end

  # "me manda a apólice" e, em seguida, "manda em pdf": o segundo turno marcou o cartão antes de o primeiro mandar o arquivo.
  it 'o pedido repetido antes de o PDF sair não manda outro, nem vira uma volta; o escrito depois de receber, sim' do
    escrever = ->(quando) { create(:message, account: account, conversation: conversa, message_type: :incoming, created_at: quando).id }
    repetido = described_class.cartao(apolice, de_novo: escrever.call(5.seconds.ago))
    postar(described_class.cartao(apolice), 'turno-1')
    expect { postar(repetido, 'turno-2') }.not_to have_enqueued_job(Autonomia::Agents::Operate::CoberturaLidaJob)
    expect(enviados.count).to eq(1)

    enviados.sole.update!(created_at: 1.minute.ago)
    postar(described_class.cartao(apolice, de_novo: escrever.call(Time.current)), 'turno-3')
    expect(enviados.count).to eq(2)
  end

  it 'com uma pessoa na conversa, o arquivo fica numa nota para ela' do
    conversa.update!(assignee: create(:user, account: account, role: :agent))
    postar(described_class.cartao(apolice), 'turno-1')

    expect(enviados.sole.private).to be(true)
    expect(motivo).to be_nil
  end

  it 'o seguro de outra pessoa, de outra conta ou de um número que ninguém reconhece não sai' do
    de_outro = com_pdf(create(:carteira_apolice, account: account, dono_documento: '40050060007'))
    expect(motivo(described_class.cartao(de_outro))).to eq('nao_e_dele')

    de_fora = com_pdf(create(:carteira_apolice, dono_documento: '10020030088'))
    expect(motivo(described_class.cartao(de_fora))).to eq('apolice_sumiu')

    apolice
    contato.update!(phone_number: '+5511900000099')
    apolice.update!(contact: create(:contact, account: account))
    expect(motivo).to eq('nao_e_dele')
    postar(described_class.cartao(apolice), 'turno-1')
    expect(enviados).to be_empty
  end

  # #4147: por QR Code vale para onde a resposta vai, e o endereço fica na ficha.
  context 'with WhatsApp by QR Code' do
    let(:caixa) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
    let(:contato) do
      create(:contact, account: account, phone_number: '+5511900000031', custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000031@c.us' })
    end
    let(:conversa) do
      create(:conversation, account: account, inbox: caixa, contact: contato, assignee: nil,
                            contact_inbox: create(:contact_inbox, contact: contato, inbox: caixa))
    end

    it 'o PDF sai para o dono do número' do
      postar(described_class.cartao(apolice), 'turno-1')
      expect(enviados.sole.attachments.sole.file.blob).to eq(apolice.pdf.blob)
    end

    it 'não sai quando a ficha passou para outro WhatsApp, quando ela tem dois nesta caixa, nem no grupo' do
      cartao = described_class.cartao(apolice)
      contato.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000099@c.us' })
      expect(motivo(cartao)).to eq('nao_e_dele')

      contato.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000031@c.us' })
      expect(motivo(cartao)).to be_nil
      create(:contact_inbox, contact: contato, inbox: caixa)
      expect(motivo(cartao)).to eq('nao_e_dele')

      ContactInbox.where(contact: contato).where.not(id: conversa.contact_inbox_id).delete_all
      contato.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '120363000000000001@g.us' })
      expect(motivo(cartao)).to eq('nao_e_dele')
    end
  end

  it 'num canal em que não se sabe de quem é o número, o PDF não sai' do
    conversa.update!(inbox: create(:inbox, account: account))

    expect(motivo).to eq('nao_e_dele')
    postar(described_class.cartao(apolice), 'turno-1')
    expect(enviados).to be_empty
  end

  # A resposta do turno diz que o PDF foi. Sem isto o cliente ficaria esperando (#4146).
  it 'o que não saiu no turno do cliente vira uma volta do agente; o repetido e o turno de evento, não' do
    volta = Autonomia::Agents::Operate::CoberturaLidaJob
    cartao = described_class.cartao(apolice)
    apolice.update!(coberturas: { 'linhas' => [], 'diferente' => { 'caso' => 'outro' } })
    expect { postar(cartao, 'turno-1') }
      .to have_enqueued_job(volta).with(conversa.id, include('agente' => 1, 'apolice' => apolice.id, 'assunto' => 'pdf', 'mensagem' => 1)).once
    expect { postar(cartao, 'evento', msg: nil) }.not_to have_enqueued_job(volta)

    com_pdf(apolice)
    expect { %w[turno-2 turno-3].each { |token| postar(described_class.cartao(apolice), token) } }.not_to have_enqueued_job(volta)
    expect(enviados.count).to eq(1)
  end

  it 'o que o canal recusou depois de postado também vira uma volta; o outro PDF do mesmo turno, que chegou, não' do
    antes = Autonomia::Agents::Operate::CartoesAntesDaFala
    outra = com_pdf(create(:carteira_apolice, account: account, contact: contato, dono_documento: apolice.dono_documento))
    cartao, da_outra = [apolice, outra].map { |uma| described_class.cartao(uma).merge('token' => "turno-1-#{uma.id}") }
    [cartao, da_outra].each { |um| postar(um, um['token']) }
    enviados.order(:id).first.update!(status: :failed)

    expect { antes.esperar_no_turno(conversa, [cartao, da_outra], agent_id: 1, msg: 1) }
      .to have_enqueued_job(Autonomia::Agents::Operate::CoberturaLidaJob).with(conversa.id, include('apolice' => apolice.id)).once
    expect { antes.esperar_no_turno(conversa, [cartao], agent_id: 1, msg: nil) }.not_to have_enqueued_job
  end

  it 'o reenvio que não saiu volta como reenvio, com a mensagem em que ele pediu' do
    guardar_pdf_na(apolice, conteudo: '%PDF-1 trocado')
    volta = Autonomia::Agents::Operate::CoberturaLidaJob
    [true, 7].each do |de_novo|
      expect { postar(described_class.cartao(apolice, de_novo: de_novo), "turno-#{de_novo}") }
        .to have_enqueued_job(volta).with(conversa.id, include('assunto' => 'pdf', 'de_novo' => de_novo))
    end
  end

  it 'na volta do agente, o que o canal recusou sai de novo com o mesmo token, uma vez' do
    cartao = described_class.cartao(apolice)
    postar(cartao, 'evento', msg: nil)
    enviados.sole.update!(status: :failed)
    2.times { postar(cartao, 'evento', msg: nil) }

    expect(enviados.count).to eq(2)
    expect(Autonomia::Agents::Operate::CartoesAntesDaFala.faltou?(conversa, 'evento')).to be(false)
  end

  it 'o PDF que a corretora trocou entre a conferência e o envio não sai' do
    cartao = described_class.cartao(apolice)
    allow(described_class).to receive(:motivo_para_nao_postar).and_return(nil)
    guardar_pdf_na(apolice, conteudo: '%PDF-1 de outra pessoa')

    expect { postar(cartao, 'turno-1') }.to have_enqueued_job(Autonomia::Agents::Operate::CoberturaLidaJob)
    expect(enviados).to be_empty
  end

  it 'o PDF trocado, tirado ou que a corretora ainda precisa conferir não sai' do
    cartao = described_class.cartao(apolice)
    apolice.update!(coberturas: { 'linhas' => [], 'diferente' => { 'caso' => 'outro' } })
    expect(motivo(cartao)).to eq('pdf_mudou')

    com_pdf(apolice)
    expect(motivo(cartao)).to eq('pdf_mudou')
    expect(motivo(described_class.cartao(apolice))).to be_nil

    apolice.pdf.purge
    expect(motivo(cartao)).to eq('pdf_mudou')
  end
end
