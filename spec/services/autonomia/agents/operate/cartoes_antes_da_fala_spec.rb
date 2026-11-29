require 'rails_helper'

# #3273 (T11): o PDF da cotação de auto é um cartão "antes da fala" (`posicao: 'antes'`). A ferramenta só o marca; ele sai
# sob o lock da conversa, logo antes da 1ª mensagem da resposta, só quando ela sai, uma vez só. Cartão sem `posicao` (o
# comparativo da Bia) e agente sem cartão seguem exatamente como antes. Nenhuma chamada à Justos: o PDF é um blob fictício.
RSpec.describe Autonomia::Agents::Operate::CartoesAntesDaFala do
  let(:account) { conta_da_fase2.tap { |conta| conta.disable_features!('agentes_enviar_local_e_contato') } }
  let(:cloud) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { cloud.inbox }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, source_id: '5511900000000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact_inbox: contact_inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) { criar_principal(account) }
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
  let(:entrega) { Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao }
  let(:comparativo) { Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo }
  let(:linhas) { [] }
  let(:nao_enviados) { [] }
  let!(:pergunta) { mensagem_do_cliente('placa ABC1D23, quero cotar') }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    ActiveJob::Base.queue_adapter.enqueued_jobs.clear
    allow(Rails.logger).to receive(:info).and_call_original
    allow(Rails.logger).to receive(:info).with(a_string_including('cartao_descartado')) { |linha| linhas << linha }
    allow(Rails.logger).to receive(:info).with(a_string_including('cartao_nao_enviado')) { |linha| nao_enviados << linha }
    allow(described_class).to receive(:postar!).and_call_original
  end

  def mensagem_do_cliente(texto)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: texto)
  end

  def blob_do_pdf
    ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("%PDF-1.4\n%%EOF\n"), filename: entrega::NOME_DO_ARQUIVO, content_type: 'application/pdf', identify: false,
      metadata: Autonomia::Agents::Tools::EntregaDeArquivo.marca(run_id: nil, finalidade: entrega::FINALIDADE)
    )
  end

  # Sem dado pessoal: a cotação só com o que a entrega lê (o PDF gravado e a gravação dele).
  def cotacao_de_auto(gravacao: 1)
    Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversation, agent: agent, quote_id: 'q-teste',
                                             chave_do_pedido: 'chave-teste', pdf: { 'blob_id' => blob_do_pdf.id, 'gravacao' => gravacao },
                                             gravado: { 'chave' => 'completo', 'gravacao' => gravacao })
  end

  def cotacao_de_viagem
    Autonomia::Agents::CotacaoDeViagem.create!(
      account: account, conversation: conversation, agent: agent, id_cotacao: '0',
      pedido: { 'destinos' => ['FR'], 'destinos_nomes' => ['França'], 'data_saida' => '2027-01-15',
                'data_retorno' => '2027-01-20', 'idades' => [40], 'motivo' => nil, 'universal' => {} },
      planos: [{ 'codigo' => 'P1', 'nome' => 'Exemplo UA 80', 'preco_total' => '96.0', 'max_parcelas' => 12,
                 'idade_minima' => 0, 'idade_maxima' => 85, 'faixas' => [{ 'de' => 0, 'ate' => 85, 'valor' => '96.0' }],
                 'coberturas' => [{ 'id_beneficio' => 2899, 'nome' => 'Despesas Médicas', 'valor' => '$80.000', 'moeda' => 'USD' }] }]
    )
  end

  # O modelo chama a ferramenta durante a resposta: o cartão é marcado no turno. `superada_por`: o cliente escreve de novo
  # durante a IA.
  def responde(reply, cartoes, superada_por: nil)
    resultado = Autonomia::Agents::AnswerResult.new(reply: reply, confidence: 0.9, handoff: { should: false, reason: nil })
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**kwargs|
      answerer = instance_double(Autonomia::Agents::Answerer)
      allow(answerer).to receive(:answer) do
        cartoes.each { |cartao| kwargs[:delivery].trocar_cartao(cartao) }
        superar(superada_por) if superada_por
        resultado
      end
      answerer
    end
  end

  def superar(mensagem)
    conversation.update!(additional_attributes: conversation.additional_attributes.to_h.merge(
      Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY => { 'pending_message_id' => mensagem.id }
    ))
  end

  def perform(mensagem = pergunta)
    Autonomia::Agents::Operate::Responder.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: mensagem.id).perform
  end

  def enviadas
    conversation.messages.outgoing.order(:id).to_a
  end

  def pdfs
    enviadas.select { |mensagem| mensagem.content_attributes.key?(entrega::CHAVE) }
  end

  def token_de(cotacao, gravacao = 1)
    "mensagem:#{pergunta.id}:cartao:cotacao_auto:#{cotacao.id}:#{gravacao}"
  end

  def jobs_dos_cartoes
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |item| item[:job] == Autonomia::Agents::Operate::EnviarCartoesJob }
  end

  def rodar_cartoes
    2.times do
      enviadas.each { |mensagem| mensagem.update_column(:source_id, "wamid.#{mensagem.id}") if mensagem.source_id.blank? } # rubocop:disable Rails/SkipsModelValidations
      jobs = jobs_dos_cartoes
      ActiveJob::Base.queue_adapter.enqueued_jobs.delete_if { |item| jobs.include?(item) }
      jobs.each { |item| item[:job].perform_now(*ActiveJob::Arguments.deserialize(item[:args])) }
    end
  end

  describe 'entrega clássica' do
    it 'o PDF é criado antes da resposta (id menor), como anexo sem texto' do
      cotada = cotacao_de_auto
      responde('Achei o seu carro. Seguem as 3 opções: ...', [entrega.cartao(cotada)])
      perform

      pdf, resposta = enviadas
      expect(enviadas.size).to eq(2)
      expect(pdf).to eq(pdfs.sole)
      expect(pdf.id).to be < resposta.id
      expect(pdf.content).to be_blank
      expect(pdf.private).to be(false)
      expect(pdf.attachments.sole.file.blob.id).to eq(cotada.pdf['blob_id'])
    end

    it 'o PDF leva o token do turno e a cotação; a resposta não vira âncora de cartão' do
      cotada = cotacao_de_auto
      responde('Achei o seu carro. Seguem as 3 opções: ...', [entrega.cartao(cotada)])
      perform

      pdf, resposta = enviadas
      expect(pdf.content_attributes).to include(entrega::CHAVE => cotada.id, 'autonomia_agent_id' => agent.id,
                                                'autonomia_cartao_token' => token_de(cotada))
      expect(resposta.content).to eq('Achei o seu carro. Seguem as 3 opções: ...')
      expect(resposta.content_attributes.keys).not_to include('autonomia_cartoes')
      expect(jobs_dos_cartoes).to be_empty
    end

    it 'turno descartado (o cliente escreveu durante a IA): nem o PDF nem a resposta, e o descarte fica registrado' do
      responde('Seguem as opções.', [entrega.cartao(cotacao_de_auto)], superada_por: mensagem_do_cliente('é outro carro'))

      expect(perform.status).to eq(:silenced)
      expect(enviadas).to be_empty
      expect(described_class).not_to have_received(:postar!)
      expect(linhas.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=turno_superado')
    end

    it 'perform repetido (retry): o PDF sai uma vez' do
      responde('Seguem as opções.', [entrega.cartao(cotacao_de_auto)])
      2.times { perform }

      expect(pdfs.size).to eq(1)
      expect(enviadas.size).to eq(2)
    end

    it 'outro plano gravado depois do cartão: o PDF velho não sai (plano_mudou), e a resposta sai' do
      cotada = cotacao_de_auto(gravacao: 1)
      cartao = entrega.cartao(cotada)
      cotada.update!(pdf: cotada.pdf.merge('gravacao' => 2))
      responde('Seguem as opções.', [cartao])
      perform

      expect(pdfs).to be_empty
      expect(enviadas.map(&:content)).to eq(['Seguem as opções.'])
      expect(linhas.sole).to include("conv=#{conversation.id}", 'motivo=plano_mudou')
    end

    it 'falha ao postar o PDF não impede a resposta: o PDF volta, a resposta sai e o erro fica registrado' do
      allow(entrega).to receive(:new).and_wrap_original do |original, **kwargs|
        original.call(**kwargs).tap do |instancia|
          allow(instancia).to receive(:postar!).and_wrap_original do |postar|
            postar.call
            raise ActiveRecord::StatementInvalid, 'falha fictícia'
          end
        end
      end
      responde('Seguem as opções.', [entrega.cartao(cotacao_de_auto)])
      perform

      expect(pdfs).to be_empty
      expect(enviadas.map(&:content)).to eq(['Seguem as opções.'])
      expect(nao_enviados.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=erro_ao_postar')
    end
  end

  describe 'agentes que não são o contratado Justos (R-P3)' do
    it 'agente comum sem cartão: CartoesAntesDaFala não é chamado e a resposta sai como sempre' do
      responde('Oi! Como posso ajudar?', [])
      perform

      expect(described_class).not_to have_received(:postar!)
      expect(enviadas.map(&:content)).to eq(['Oi! Como posso ajudar?'])
      expect(enviadas.sole.content_attributes.keys).not_to include('autonomia_cartoes', 'autonomia_cartao_token', entrega::CHAVE)
    end

    it 'comparativo da Bia (cartão sem posicao): continua na âncora e sai depois da resposta, sem passar por aqui' do
      cotada = cotacao_de_viagem
      responde('França, de 15/01 a 20/01: 1. Exemplo UA 80...', [comparativo.cartao(cotada)])
      perform

      expect(described_class).not_to have_received(:postar!)
      ancora = enviadas.sole
      expect(ancora.content_attributes['autonomia_cartoes']).to eq(
        [{ 'tipo' => 'comparativo_viagem', 'chave' => cotada.id.to_s, 'rich_message' => nil,
           'token' => "mensagem:#{pergunta.id}:cartao:comparativo_viagem:#{cotada.id}" }]
      )
      rodar_cartoes
      expect(enviadas.first).to eq(ancora)
      expect(enviadas.last.content_attributes[comparativo::CHAVE]).to eq(cotada.id)
    end
  end

  describe 'entrega em pedaços' do
    around { |example| with_modified_env(AI_HUMANIZE_DELIVERY: 'true') { example.run } }

    before do
      digitando = instance_double(Autonomia::Agents::Operate::TypingIndicator, on: nil, off: nil)
      allow(Autonomia::Agents::Operate::TypingIndicator).to receive(:new).and_return(digitando)
    end

    def pedacos_agendados
      job = ActiveJob::Base.queue_adapter.enqueued_jobs.reverse.find { |item| item[:job] == Autonomia::Agents::Operate::ChunkedDeliveryJob }
      ActiveJob::Arguments.deserialize(job[:args])[3]
    end

    def entregar(pedacos, indice)
      Autonomia::Agents::Operate::ChunkedDeliveryJob.new.perform(conversation.id, agent_inbox.id, pergunta.id, pedacos, indice, {})
    end

    it 'o Responder põe só as referências no 1º pedaço; o PDF sai antes do pedaço 0 e uma vez só no retry' do
      cotada = cotacao_de_auto
      responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotada)])
      perform
      pedacos = pedacos_agendados
      expect(pedacos.first['marca'][described_class::NO_PRIMEIRO_PEDACO]).to eq(
        [{ 'tipo' => 'cotacao_auto', 'chave' => "#{cotada.id}:1", 'token' => token_de(cotada) }]
      )
      expect(pedacos.drop(1).map { |pedaco| pedaco['marca'].to_h.key?(described_class::NO_PRIMEIRO_PEDACO) }).to all(be(false))
      expect(enviadas).to be_empty

      2.times { entregar(pedacos, 0) }
      (1...pedacos.size).each { |indice| entregar(pedacos, indice) }

      expect(enviadas.first).to eq(pdfs.sole)
      expect(enviadas.size).to eq(pedacos.size + 1)
      expect(enviadas.second.content_attributes.keys).not_to include(described_class::NO_PRIMEIRO_PEDACO)
    end

    it 'o turno mudou antes do 1º pedaço: o PDF não sai, e o descarte fica registrado' do
      responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotacao_de_auto)])
      perform
      pedacos = pedacos_agendados
      superar(mensagem_do_cliente('é outro carro'))
      entregar(pedacos, 0)

      expect(enviadas).to be_empty
      expect(linhas.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=turno_mudou')
    end

    it 'agente sem cartão antes: os pedaços saem como sempre e CartoesAntesDaFala não é chamado' do
      responde("Oi!\n\nComo posso ajudar?", [])
      perform
      pedacos = pedacos_agendados
      expect(pedacos.map { |pedaco| pedaco['marca'].to_h.key?(described_class::NO_PRIMEIRO_PEDACO) }).to all(be(false))

      pedacos.each_index { |indice| entregar(pedacos, indice) }
      expect(described_class).not_to have_received(:postar!)
      expect(enviadas.size).to eq(pedacos.size)
    end
  end

  describe '.postada?' do
    it 'confere o token pelo atributo, não só pelo texto' do
      cotada = cotacao_de_auto
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent_bot,
                       content: 'cita o token', content_attributes: { 'outro' => token_de(cotada) })
      expect(described_class.postada?(conversation, token_de(cotada))).to be(false)

      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent_bot,
                       content: '', content_attributes: { 'autonomia_cartao_token' => token_de(cotada) })
      expect(described_class.postada?(conversation, token_de(cotada))).to be(true)
    end
  end
end
