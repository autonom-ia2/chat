require 'rails_helper'

# A VARREDURA DA PR C: NENHUM CAMINHO DO FLUXO ASSÍNCRONO GRAVA MENSAGEM PÚBLICA DE TEXTO QUE NÃO VENHA DO MODELO.
#
# Duas metades, e cada uma pega o que a outra não vê:
#
#   - ESTÁTICA: todo ponto do fluxo (motor, publicador, ferramentas, turno de evento, aviso ao atendente) que cria
#     mensagem é conhecido, e cada um só cria o que pode — o publicador, anexo com `content: nil`; o aviso ao
#     atendente e a nota interna da ferramenta para a equipe (chat#612), nota com `private: true`; o turno de evento, o
#     texto que o modelo devolveu; a entrega do comparativo do seguro viagem (#3211) e a do voucher (#3246), o PDF sem legenda;
#     a entrega da cotação de auto (#3273), o PDF da Justos sem legenda; a entrega da
#     minuta do seguro garantia (#3967), o PDF da Akad sem legenda, e a da apólice e dos
#     boletos, também; o lembrete de vencimento da garantia (#3991), só o modelo aprovado pela Meta, fora da janela
#     (dentro dela quem fala é o turno de evento); a entrega da apólice que o cliente pediu (#4146), o PDF sem legenda e, fora
#     do WhatsApp (#4147), a nota com `private: true` que diz à equipe onde ele saiu.
#     Um 12º ponto, ou um desses mudando o que grava,
#     reprova aqui: é assim que a frase pronta voltaria.
#   - DINÂMICA: os caminhos reais do motor (começo, recusa, conclusão, falha, prazo, varredor, a execução que
#     atravessou o deploy com as frases do especialista nos argumentos) rodam, e toda mensagem pública do bot na
#     conversa é um arquivo sem texto. A fala da Lia vem depois, no `EventoJob`, e só dele.
RSpec.describe 'Fluxo assíncrono sem texto pronto' do # rubocop:disable RSpec/DescribeClass
  describe 'estatica' do
    let(:raizes_do_fluxo) { %w[app/services/autonomia/agents/tools app/jobs/autonomia/agents/tools] }
    let(:arquivos_do_turno) do
      %w[app/jobs/autonomia/agents/operate/evento_job.rb app/services/autonomia/agents/operate/aviso_ao_atendente.rb
         app/services/autonomia/agents/operate/responder_ao_evento.rb]
    end
    let(:criadores) { ['MessageBuilder', 'messages.create', 'messages.new', 'messages.build', 'Message.create', 'Message.new'] }

    def arquivos_do_fluxo
      raizes_do_fluxo.flat_map { |raiz| Dir[Rails.root.join(raiz, '**', '*.rb').to_s] }
                     .map { |caminho| Pathname(caminho).relative_path_from(Rails.root).to_s } + arquivos_do_turno
    end

    # -> { caminho => [nó de chamada `Messages::MessageBuilder.new`] }
    def chamadas_ao_builder(caminho)
      achadas = []
      visitar = lambda do |no|
        next unless no.is_a?(Prism::Node)

        achadas << no if no.is_a?(Prism::CallNode) && no.name == :new && no.receiver&.slice == 'Messages::MessageBuilder'
        no.compact_child_nodes.each { |filho| visitar.call(filho) }
      end
      visitar.call(Prism.parse_file(Rails.root.join(caminho).to_s).value)
      achadas
    end

    # O valor do parâmetro `chave` montado dentro do `ActionController::Parameters.new(...)` desta chamada, em texto.
    def parametro(chamada, chave)
      pares_dos_parametros(chamada).find { |par| par.key.respond_to?(:unescaped) && par.key.unescaped == chave.to_s }&.value&.slice
    end

    def pares_dos_parametros(chamada)
      parametros = chamada.arguments.arguments.find { |arg| arg.is_a?(Prism::CallNode) && arg.receiver&.slice == 'ActionController::Parameters' }
      parametros.arguments.arguments.select { |arg| arg.respond_to?(:elements) }.flat_map(&:elements)
    end

    it 'so onze arquivos do fluxo criam mensagem' do
      criam = arquivos_do_fluxo.select { |caminho| criadores.any? { |criador| File.read(Rails.root.join(caminho)).include?(criador) } }

      expect(criam).to contain_exactly('app/services/autonomia/agents/tools/async_publisher.rb',
                                       'app/services/autonomia/agents/tools/nota_interna.rb',
                                       'app/services/autonomia/agents/operate/aviso_ao_atendente.rb',
                                       'app/services/autonomia/agents/operate/responder_ao_evento.rb',
                                       'app/services/autonomia/agents/tools/native/seguro_viagem/entrega_do_comparativo.rb',
                                       'app/services/autonomia/agents/tools/native/seguro_viagem/entrega_do_voucher.rb',
                                       'app/services/autonomia/agents/tools/native/seguro_auto/entrega_da_cotacao.rb',
                                       'app/services/autonomia/agents/tools/native/seguro_garantia/entrega_da_minuta.rb',
                                       'app/services/autonomia/agents/tools/native/seguro_garantia/entrega_dos_documentos.rb',
                                       'app/services/autonomia/agents/tools/native/seguro_garantia/lembrete_de_vencimento.rb',
                                       'app/services/autonomia/agents/tools/native/seguros_do_cliente/entrega_da_apolice.rb')
    end

    # #4146: o PDF da apólice também sai sem legenda; quem fala depois dele é o modelo. #4147: a nota é só da equipe.
    it 'a entrega da apolice so cria anexo sem texto e a nota privada' do
      do_pdf, nota = chamadas = chamadas_ao_builder('app/services/autonomia/agents/tools/native/seguros_do_cliente/entrega_da_apolice.rb')

      expect(chamadas.size).to eq(2)
      expect(parametro(do_pdf, :content)).to eq('nil')
      expect(parametro(do_pdf, :attachments)).to eq('[blob.signed_id]')
      expect(parametro(nota, :private)).to eq('true')
    end

    it 'o publicador so cria anexo, sem texto' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/async_publisher.rb').sole

      expect(parametro(chamada, :content)).to eq('nil')
      expect(parametro(chamada, :attachments)).to eq('[corpo.anexo]')
    end

    # #3211: o PDF do comparativo do seguro viagem sai sem legenda; quem fala junto do arquivo é o modelo.
    it 'a entrega do comparativo so cria anexo, sem texto' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/native/seguro_viagem/entrega_do_comparativo.rb').sole

      expect(parametro(chamada, :content)).to eq('nil')
      expect(parametro(chamada, :attachments)).to eq('[blob.signed_id]')
    end

    # #3246: o PDF do voucher do seguro viagem também sai sem legenda; quem fala junto do arquivo é o modelo.
    it 'a entrega do voucher so cria anexo, sem texto' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/native/seguro_viagem/entrega_do_voucher.rb').sole

      expect(parametro(chamada, :content)).to eq('nil')
      expect(parametro(chamada, :attachments)).to eq('[blob.signed_id]')
    end

    # #3273: o PDF da cotação de auto também sai sem legenda; quem fala depois dele é o modelo.
    it 'a entrega da cotacao de auto so cria anexo, sem texto' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/native/seguro_auto/entrega_da_cotacao.rb').sole

      expect(parametro(chamada, :content)).to eq('nil')
      expect(parametro(chamada, :attachments)).to eq('[blob.signed_id]')
    end

    # #3967: o PDF da minuta da garantia também sai sem legenda; quem fala depois dele é o modelo.
    it 'a entrega da minuta da garantia so cria anexo, sem texto' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/native/seguro_garantia/entrega_da_minuta.rb').sole

      expect(parametro(chamada, :content)).to eq('nil')
      expect(parametro(chamada, :attachments)).to eq('[blob.signed_id]')
    end

    # #3967: a apólice e os boletos chegam sozinhos, um arquivo por mensagem, sem frase pronta.
    it 'a entrega da apolice e dos boletos da garantia so cria anexo, sem texto' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/native/seguro_garantia/entrega_dos_documentos.rb').sole

      expect(parametro(chamada, :content)).to eq('nil')
      expect(parametro(chamada, :attachments)).to eq('[blob.signed_id]')
    end

    # #3991: o texto do lembrete é o corpo do modelo que a Meta aprovou; o envio leva o modelo (`template_params`).
    it 'o lembrete de vencimento so cria o modelo aprovado' do
      arvore = Prism.parse_file(Rails.root.join('app/services/autonomia/agents/tools/native/seguro_garantia/lembrete_de_vencimento.rb').to_s).value
      nos = []
      visitar = lambda do |no|
        nos << no
        no.compact_child_nodes.each { |filho| visitar.call(filho) }
      end
      visitar.call(arvore)
      chamada = nos.select { |no| no.is_a?(Prism::CallNode) && no.name == :new && no.receiver&.slice == 'Autonomia::LiteralMessageBuilder' }.sole
      escrita = nos.find { |no| no.is_a?(Prism::LocalVariableWriteNode) && no.name == :params }
      params = escrita.value.elements.to_h { |par| [par.key.unescaped, par.value.slice] }

      expect(chamada.arguments.slice).to include('literal_template_params: true')
      expect(params).to include('template_params' => 'template_params', 'message_type' => "'outgoing'")
    end

    it 'o aviso ao atendente so cria nota privada' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/operate/aviso_ao_atendente.rb').sole

      expect(parametro(chamada, :private)).to eq('true')
    end

    # chat#612: o que as seguradoras escreveram ao recusar vai para a equipe, nunca para o cliente.
    it 'a nota interna da ferramenta so cria nota privada' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/tools/nota_interna.rb').sole

      expect(parametro(chamada, :private)).to eq('true')
    end

    it 'o turno de evento so publica o texto que o modelo devolveu' do
      chamada = chamadas_ao_builder('app/services/autonomia/agents/operate/responder_ao_evento.rb').sole

      # #1479: o conteúdo é o texto do modelo, ou a versão em texto da interação que o próprio modelo pediu.
      expect(parametro(chamada, :content)).to eq('content')
      expect(parametro(chamada, :private)).to eq('false')
      entrega = File.read(Rails.root.join('app/services/autonomia/agents/operate/responder_ao_evento.rb'))
      expect(entrega).to include('content, formato = com_interacao(text, interacao)')
      expect(entrega).to include('outcome = classic_deliver(result)')
    end
  end

  describe 'dinamica' do
    let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
    let(:inbox) { create(:inbox, account: account) }
    let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
    let(:agent_bot) { create(:agent_bot, account: account) }
    let(:agent) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'custom', status: :active, enabled: true,
                                       instruction: 'Atenda.')
    end
    let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
    let(:progress) { Autonomia::Agents::Tools::Progress }
    let(:job) { Autonomia::Agents::Tools::AsyncRunJob }
    # As frases que a execução anterior à PR C levava no pedido: nenhuma pode aparecer.
    let(:frases_antigas) { { 'espera' => 'Estou vendo isso.', 'falhou' => 'Não deu.', 'comparativo_legenda' => 'Segue.' } }

    around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

    before { stub_arquivo }

    def execucao(notify_customer: true, expires_at: 3.minutes.from_now)
      run = Autonomia::Agents::ToolRun.open!(agent: agent, slug: 'consultar_cotacao', arguments: { 'frases_ao_cliente' => frases_antigas },
                                             scope: { conversation_id: conversation.id, agent_inbox_id: agent_inbox.id })
      run.promote!(expected_chunks: 0, notify_customer: notify_customer, expires_at: expires_at)
      run
    end

    def cenario(tool, expires_at: 3.minutes.from_now, passadas: [0, 1])
      register_async_tool(tool)
      run = execucao(expires_at: expires_at)
      passadas.each { |tentativa| job.new.perform(run.id, tentativa) }
      run
    end

    def mensagens_publicas_do_bot
      Message.where(sender_type: 'AgentBot', private: false)
    end

    it 'em nenhum caminho do motor sai mensagem publica com texto' do
      # Arrange / Act — um cenário por caminho, cada um numa execução própria desta conversa
      cenario(build_async_tool(poll: progress.done(deliveries: [arquivo_de_teste, 'texto que não sai']), resultado: true))
      cenario(build_async_tool(handle: { 'recusa' => 'faltam_dados' }, poll: progress.done(evento: 'falta_dado')))
      cenario(build_async_tool(poll: progress.failed('portal_fora')))
      cenario(build_async_tool(poll: progress.done), expires_at: 1.minute.ago, passadas: [0])
      cenario(build_async_tool(poll: progress.running, closing: [arquivo_de_teste], resultado: true, resta: true))
        .tap { |run| run.update!(expires_at: 10.minutes.ago) }
      Autonomia::Agents::Tools::ReapStaleRunsJob.new.perform
      Autonomia::Agents::Tools::AsyncPublishJob.new.perform(Autonomia::Agents::ToolRun.last.id, 'o fecho antigo adiado', 30)

      # Assert — só arquivos, sem texto; e cada caminho disparou o seu evento
      expect(mensagens_publicas_do_bot).to be_present
      expect(mensagens_publicas_do_bot.map { |mensagem| [mensagem.content, mensagem.attachments.size] }.uniq).to eq([[nil, 1]])
      tipos = enqueued_jobs.select { |item| item[:job] == Autonomia::Agents::Operate::EventoJob }.map { |item| item[:args].second }
      expect(tipos).to include('cotacao_comecou', 'concluida', 'falta_dado', 'falhou', 'encerrada_por_prazo')
    end

    it 'o turno de evento e o unico que fala, com a fala do modelo, uma vez por evento' do
      lia_responde('fala da Lia')
      run = cenario(build_async_tool(poll: progress.failed('portal_fora')))

      3.times { rodar_eventos }

      falas = mensagens_publicas_do_bot.where.not(content: nil)
      expect(falas.map(&:content)).to eq(['fala da Lia', 'fala da Lia'])
      expect(falas.map { |mensagem| mensagem.content_attributes['autonomia_evento'] }).to eq(["#{run.id}:cotacao_comecou", "#{run.id}:falhou"])
      expect(Message.all.filter_map(&:content).join).not_to include(*frases_antigas.values)
    end
  end
end
