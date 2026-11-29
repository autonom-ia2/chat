require 'rails_helper'

# #3273 (T11, correção 1): o PDF da cotação de auto é um cartão "antes da fala" (`posicao: 'antes'`). A ferramenta só o
# marca; o turno com ele vai sempre pela cadeia de pedaços, o pedaço 0 posta o PDF e só posta o texto depois que o PDF
# saiu para o canal (o `source_id` da Cloud). A prova é pelo estado do canal e da fila, não pelo id das mensagens.
# Cartão sem `posicao` (o comparativo da Bia) e agente sem cartão seguem exatamente como antes. Nenhuma chamada à
# Justos: o PDF é um blob fictício.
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
  let(:degradadas) { [] }
  let!(:pergunta) { mensagem_do_cliente('placa ABC1D23, quero cotar') }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    ActiveJob::Base.queue_adapter.enqueued_jobs.clear
    allow(Rails.logger).to receive(:info).and_call_original
    allow(Rails.logger).to receive(:info).with(a_string_including('cartao_descartado')) { |linha| linhas << linha }
    allow(Rails.logger).to receive(:info).with(a_string_including('cartao_nao_enviado')) { |linha| nao_enviados << linha }
    allow(Rails.logger).to receive(:info).with(a_string_including('fala_degradada')) { |linha| degradadas << linha }
    allow(described_class).to receive(:postar!).and_call_original
    digitando = instance_double(Autonomia::Agents::Operate::TypingIndicator, on: nil, off: nil)
    allow(Autonomia::Agents::Operate::TypingIndicator).to receive(:new).and_return(digitando)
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

  def pedacos_postados
    enviadas.select { |mensagem| mensagem.content_attributes.key?('autonomia_chunk_index') }
  end

  def token_de(cotacao, gravacao = 1)
    "mensagem:#{pergunta.id}:cartao:cotacao_auto:#{cotacao.id}:#{gravacao}"
  end

  def jobs_dos_cartoes
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |item| item[:job] == Autonomia::Agents::Operate::EnviarCartoesJob }
  end

  def rodar_cartoes
    2.times do
      enviadas.each { |mensagem| sair_para_o_canal(mensagem) if mensagem.source_id.blank? }
      jobs = jobs_dos_cartoes
      ActiveJob::Base.queue_adapter.enqueued_jobs.delete_if { |item| jobs.include?(item) }
      jobs.each { |item| item[:job].perform_now(*ActiveJob::Arguments.deserialize(item[:args])) }
    end
  end

  # O sinal da Cloud de que a mensagem saiu (`SaidaDaMensagem`): o `source_id` gravado depois da resposta da Meta.
  def sair_para_o_canal(mensagem)
    mensagem.update_column(:source_id, "wamid.#{mensagem.id}") # rubocop:disable Rails/SkipsModelValidations
  end

  def cadeia
    Autonomia::Agents::Operate::ChunkedDeliveryJob
  end

  def jobs_da_cadeia
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |item| item[:job] == cadeia }
  end

  def argumentos(item)
    ActiveJob::Arguments.deserialize(item[:args])
  end

  # Roda o job da cadeia que está na fila (e o tira dela), como o Sidekiq faria na hora marcada.
  def rodar_o_proximo
    item = jobs_da_cadeia.sole
    ActiveJob::Base.queue_adapter.enqueued_jobs.delete(item)
    cadeia.new.perform(*argumentos(item))
  end

  # O turno do Justos respondido e o pedaço 0 rodado uma vez: o PDF postado, o canal ainda sem confirmar.
  def pdf_postado_e_pendente
    cotada = cotacao_de_auto
    responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotada)])
    perform
    rodar_o_proximo
    cotada
  end

  describe 'o Responder' do
    it 'turno com o PDF vai pela cadeia mesmo sem humanização: nada sai na hora, e só as referências vão no meta' do
      cotada = cotacao_de_auto
      responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotada)])
      perform

      chunks, indice, meta = argumentos(jobs_da_cadeia.sole).values_at(3, 4, 5)
      expect(enviadas).to be_empty
      expect(indice).to eq(0)
      expect(meta[described_class::NO_META]).to eq([{ 'tipo' => 'cotacao_auto', 'chave' => "#{cotada.id}:1", 'token' => token_de(cotada) }])
      expect(chunks.map { |pedaco| pedaco['marca'].to_h.keys }.flatten).not_to include(described_class::NO_META, 'autonomia_cartoes')
    end

    describe 'com a voz ligada e áudio do cliente' do
      before do
        allow_any_instance_of(Autonomia::Agents::Operate::Responder).to receive(:voice_reply_applies?).and_return(true) # rubocop:disable RSpec/AnyInstance
        allow_any_instance_of(Autonomia::Agents::Operate::Responder).to receive(:synthesize_audio).and_return('OggS-bytes') # rubocop:disable RSpec/AnyInstance
      end

      it 'o turno com o PDF vai pela cadeia: nada sai na hora, nenhum áudio' do
        responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotacao_de_auto)])
        perform

        expect(enviadas).to be_empty
        expect(argumentos(jobs_da_cadeia.sole)[5]).to have_key(described_class::NO_META)
      end

      it 'sem cartão antes, o mesmo turno responde em voz, como sempre' do
        responde('Oi! Como posso ajudar?', [])
        perform

        expect(jobs_da_cadeia).to be_empty
        expect(enviadas.sole.content_attributes['autonomia_voice']).to be(true)
      end
    end

    # CI 226bb57acb: o turno com o PDF vai sempre pela cadeia (correção 1), e a entrega em pedaços deixa a guarda do turno
    # superado para o pedaço (`ChunkedDeliveryJob#motivo_da_parada`), como em todo agente com humanização: o Responder
    # agenda a cadeia (`:replied` sem mensagem) e o pedaço 0 para antes do PDF. O `:silenced` que este spec esperava era o
    # do caminho clássico, de antes da correção 1.
    it 'turno descartado (o cliente escreveu durante a IA): nem o PDF nem a resposta, e o descarte fica registrado' do
      responde('Seguem as opções.', [entrega.cartao(cotacao_de_auto)], superada_por: mensagem_do_cliente('é outro carro'))

      outcome = perform
      expect(outcome.status).to eq(:replied)
      expect(outcome.message).to be_nil
      rodar_o_proximo

      expect(enviadas).to be_empty
      expect(jobs_da_cadeia).to be_empty
      expect(linhas.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=turno_mudou')
    end

    it 'retry de um turno já respondido com só o cartão antes: nenhum descarte ja_respondido' do
      pdf_postado_e_pendente
      sair_para_o_canal(pdfs.sole)
      rodar_o_proximo while jobs_da_cadeia.any?

      perform

      expect(pdfs.size).to eq(1)
      expect(linhas).to be_empty
    end
  end

  describe 'a cadeia: o texto espera o PDF sair para o canal' do
    it 'PDF postado e ainda pendente no canal: o pedaço 0 não sai e se reagenda em ESPERA, só conferindo o canal' do
      pdf_postado_e_pendente

      reagendado = jobs_da_cadeia.sole
      expect(enviadas).to eq([pdfs.sole])
      expect(pedacos_postados).to be_empty
      expect(argumentos(reagendado)[4]).to eq(0)
      expect(argumentos(reagendado)[5]).to include(described_class::POSTADOS => true)
      expect(reagendado[:at]).to be_within(1).of((Time.current + described_class::ESPERA).to_f)
    end

    it 'o pedaço 0 reagendado com o PDF ainda pendente se reagenda de novo, sem postar o PDF outra vez' do
      pdf_postado_e_pendente
      rodar_o_proximo

      expect(enviadas).to eq([pdfs.sole])
      expect(argumentos(jobs_da_cadeia.sole)[4]).to eq(0)
    end

    it 'o PDF saiu (source_id): o pedaço 0 sai no job seguinte, e o PDF continua um só' do
      pdf_postado_e_pendente
      sair_para_o_canal(pdfs.sole)
      rodar_o_proximo

      expect(pedacos_postados.map { |pedaco| pedaco.content_attributes['autonomia_chunk_index'] }).to eq([0])
      expect(pdfs.size).to eq(1)
      expect(degradadas).to be_empty
    end

    it 'no TETO com o PDF ainda pendente: o texto sai assim mesmo, degradado' do
      pdf_postado_e_pendente
      travel(described_class::TETO + 1.second)
      rodar_o_proximo

      expect(pedacos_postados.size).to eq(1)
      expect(degradadas.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=anterior_pendente')
    end

    it 'o PDF falhou no canal: o texto sai assim mesmo, degradado' do
      pdf_postado_e_pendente
      pdfs.sole.update_column(:status, Message.statuses[:failed]) # rubocop:disable Rails/SkipsModelValidations
      rodar_o_proximo

      expect(pedacos_postados.size).to eq(1)
      expect(degradadas.sole).to include('motivo=anterior_falhou')
    end

    it 'o turno mudou antes do pedaço 0: o PDF não sai, e o descarte fica registrado' do
      responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotacao_de_auto)])
      perform
      superar(mensagem_do_cliente('é outro carro'))
      rodar_o_proximo

      expect(enviadas).to be_empty
      expect(linhas.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=turno_mudou')
    end

    it 'o turno mudou durante a espera: o texto não sai, e o PDF que já saiu não vira descarte' do
      pdf_postado_e_pendente
      superar(mensagem_do_cliente('é outro carro'))
      rodar_o_proximo

      expect(enviadas).to eq([pdfs.sole])
      expect(jobs_da_cadeia).to be_empty
      expect(linhas).to be_empty
    end

    it 'outro plano gravado depois do cartão: o PDF velho não sai (plano_mudou), e o texto sai sem esperar' do
      cotada = cotacao_de_auto(gravacao: 1)
      cartao = entrega.cartao(cotada)
      cotada.update!(gravado: cotada.gravado.merge('gravacao' => 2), pdf: {})
      responde("Achei o seu carro.\n\nSeguem as 3 opções.", [cartao])
      perform
      rodar_o_proximo

      expect(pdfs).to be_empty
      expect(pedacos_postados.size).to eq(1)
      expect(linhas.sole).to include("conv=#{conversation.id}", 'motivo=plano_mudou')
    end

    it 'falha ao postar o PDF não impede o texto: o PDF volta, o texto sai e o erro fica registrado' do
      allow(entrega).to receive(:new).and_wrap_original do |original, **kwargs|
        original.call(**kwargs).tap do |instancia|
          allow(instancia).to receive(:postar!).and_wrap_original do |postar|
            postar.call
            raise ActiveRecord::StatementInvalid, 'falha fictícia'
          end
        end
      end
      responde("Achei o seu carro.\n\nSeguem as 3 opções.", [entrega.cartao(cotacao_de_auto)])
      perform
      rodar_o_proximo

      expect(pdfs).to be_empty
      expect(pedacos_postados.size).to eq(1)
      expect(nao_enviados.sole).to include("conv=#{conversation.id}", "msg=#{pergunta.id}", 'motivo=erro_ao_postar')
    end

    it 'turno refeito pelo dono novo (@turno_segue): a parada no pedaço 0 não descarta o cartão' do
      cotada = cotacao_de_auto
      meta = described_class.no_meta([{ 'tipo' => 'cotacao_auto', 'chave' => "#{cotada.id}:1", 'token' => token_de(cotada) }])
      job = cadeia.new.tap { |instancia| instancia.instance_variable_set(:@turno_segue, true) }

      job.send(:descartar_cartoes_antes, conversation, agent_inbox, pergunta.id, meta, :dono_mudou)

      expect(linhas).to be_empty
    end
  end

  describe 'agentes que não são o contratado Justos (R-P3)' do
    it 'agente comum sem cartão: o clássico de sempre, uma mensagem, sem cadeia e sem passar por aqui' do
      responde('Oi! Como posso ajudar?', [])
      perform

      expect(described_class).not_to have_received(:postar!)
      expect(jobs_da_cadeia).to be_empty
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

    describe 'com a humanização ligada' do
      around { |example| with_modified_env(AI_HUMANIZE_DELIVERY: 'true') { example.run } }

      it 'agente sem cartão antes: o meta e os pedaços sem a chave, e cada pedaço sai sem espera nem consulta ao PDF' do
        responde("Oi!\n\nComo posso ajudar?", [])
        perform
        chunks, meta = argumentos(jobs_da_cadeia.sole).values_at(3, 5)
        expect(meta.keys).not_to include(described_class::NO_META, described_class::POSTADOS)
        allow(described_class).to receive(:saida).and_call_original

        rodar_o_proximo while jobs_da_cadeia.any?

        expect(described_class).not_to have_received(:postar!)
        expect(described_class).not_to have_received(:saida)
        expect(pedacos_postados.map { |pedaco| pedaco.content_attributes['autonomia_chunk_index'] }).to eq((0...chunks.size).to_a)
      end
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
