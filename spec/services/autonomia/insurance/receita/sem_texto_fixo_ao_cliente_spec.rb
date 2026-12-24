require 'rails_helper'

# R19 DA RECEITA DE RAMO: NENHUM TEXTO FIXO AO CLIENTE (regra do Rodrigo: mínimo de texto pronto, IA humanizada).
#
# O cliente só lê o que o modelo escreveu. Texto nosso vai para a equipe, em nota privada; arquivo vai sem legenda.
# Esta guarda varre, por AST (`VarreduraDaReceita::Mensagem`), todo lugar do módulo que cria mensagem numa conversa
# (`Messages::MessageBuilder.new`, `messages.create/new/build`, `Message.create`, `create_message`) e exige que cada
# um esteja classificado abaixo. Ponto novo sem classificação reprova.
#
# A CLASSIFICAÇÃO É CONFERIDA NO CÓDIGO, e não só declarada:
#   nota_privada     a chamada escreve `private: true`;
#   anexo_sem_texto  a chamada escreve `content: nil` ou `content: ''`;
#   fala_do_modelo   `content:` não é texto literal e `private: false` está escrito;
#   outro            o motivo explica por que não é nenhum dos três.
# E o anexo e a nota têm prova de comportamento no fim do arquivo: a mensagem que o código cria.
module TextoAoCliente
  # #3606: as ligações do WhatsApp (WAHA) entram na guarda; a mensagem fixa que o fim ruim da agente de voz mandava ao
  # cliente passou por fora dela porque o enterprise não estava aqui.
  RAIZES = %w[app/services/autonomia app/jobs/autonomia enterprise/app/services/waha/ligacoes enterprise/app/jobs/waha/ligacoes].freeze

  PONTOS = {
    'enterprise/app/services/waha/ligacoes/ia/fim_ruim.rb::Waha::Ligacoes::Ia::FimRuim#deixar_nota' =>
      { tipo: :nota_privada, motivo: 'a ligação da agente de voz que terminou mal: o motivo e quem segue com o cliente, ' \
                                     'para a equipe (#3606)' },
    'enterprise/app/services/waha/ligacoes/linha_de_saida.rb::Waha::Ligacoes::LinhaDeSaida#criar!' =>
      { tipo: :outro, motivo: 'a linha da ligação feita pelo painel (message_type activity): só o painel a mostra, não sai ' \
                              'para o canal (#3509)' },
    'enterprise/app/services/waha/ligacoes/linha_do_hibrido.rb::Waha::Ligacoes::LinhaDoHibrido#escrever!' =>
      { tipo: :outro, motivo: 'a linha da ligação recebida na caixa oficial com o Híbrido (message_type activity): só o ' \
                              'painel a mostra, não sai para o canal (#3748)' },
    'app/jobs/autonomia/agents/operate/chunked_delivery_job.rb::Autonomia::Agents::Operate::ChunkedDeliveryJob#build_message!' =>
      { tipo: :fala_do_modelo, motivo: 'cada pedaço da resposta do modelo, fatiada para o WhatsApp' },
    'app/jobs/autonomia/agents/operate/cobertura_lida_job.rb::Autonomia::Agents::Operate::CoberturaLidaJob#postar_a_nota' =>
      { tipo: :nota_privada, motivo: 'a cobertura, a parcela ou o PDF que o agente ficou de responder e não pode mais, para a equipe (#4066)' },
    'app/services/autonomia/agents/contratados/aviso_da_pausa.rb::Autonomia::Agents::Contratados::AvisoDaPausa#criar' =>
      { tipo: :nota_privada, motivo: 'o agente contratado pausado (dias grátis acabaram, sem a liberação), para a equipe (#3270)' },
    'app/services/autonomia/agents/interacao.rb::Autonomia::Agents::Interacao#sai_o_formato?' =>
      { tipo: :outro, motivo: 'mensagem montada só em memória, nunca gravada nem enviada: confere se as opções ou o link ' \
                              'da resposta do modelo podem sair no formato (#1479)' },
    'app/services/autonomia/agents/nota_do_encaminhamento.rb::Autonomia::Agents::NotaDoEncaminhamento#criar' =>
      { tipo: :nota_privada, motivo: 'o que a IA não conseguiu antes de encaminhar, para a equipe' },
    'app/services/autonomia/agents/operate/aviso_ao_atendente.rb::Autonomia::Agents::Operate::AvisoAoAtendente#postar_nota' =>
      { tipo: :nota_privada, motivo: 'o evento da cotação de que a IA não falou, para quem atende' },
    'app/services/autonomia/agents/operate/aviso_da_viagem.rb::Autonomia::Agents::Operate::AvisoDaViagem#postar_nota' =>
      { tipo: :nota_privada, motivo: 'o aviso de pagamento do seguro viagem de que a IA não falou, para a equipe (#3246b)' },
    'app/services/autonomia/agents/operate/cartoes_do_turno.rb::Autonomia::Agents::Operate::CartoesDoTurno#mensagem_com_formato!' =>
      { tipo: :outro, motivo: 'o mapa ou o cartão de contato da página que o modelo pediu pela ferramenta (#1479 F3), no ' \
                              'turno ou na ligação (#3759): conteúdo vazio com o formato, ou só a versão em texto do ' \
                              'cartão (nome, endereço, link do mapa; nome e telefone), feita do dado da página, sem frase nossa' },
    'app/services/autonomia/agents/operate/com_pessoa_proxima.rb::' \
    'Autonomia::Agents::Operate::ComPessoaProxima#nota_para_a_equipe' =>
      { tipo: :nota_privada, motivo: 'a conversa pessoal de quem é próximo do dono, que a IA não respondeu (#4009), e o story em ' \
                                     'que a pessoa marcou a empresa (#4011), para a equipe' },
    'app/services/autonomia/agents/operate/interacao_depois_do_audio.rb::Autonomia::Agents::Operate::InteracaoDepoisDoAudio#construir!' =>
      { tipo: :fala_do_modelo, motivo: 'a interação da resposta em voz (as opções, o link ou o pedido de localização que o ' \
                                       'modelo escreveu), postada depois que o áudio saiu (#1479)' },
    'app/services/autonomia/agents/operate/nao_suportada.rb::Autonomia::Agents::Operate::NaoSuportada#nota' =>
      { tipo: :nota_privada, motivo: 'a mensagem "não suportada" que o WhatsApp API não recuperou, para a equipe (#1489)' },
    'app/services/autonomia/agents/operate/reaction_materializer.rb::Autonomia::Agents::Operate::ReactionMaterializer#call' =>
      { tipo: :outro, motivo: 'mensagem de ENTRADA (incoming) que registra a reação do cliente para o modelo ler; ' \
                              'não sai para o canal' },
    'app/services/autonomia/agents/operate/responder.rb::Autonomia::Agents::Operate::Responder#post_audio_reply!' =>
      { tipo: :anexo_sem_texto, motivo: 'o áudio sintetizado da resposta do modelo, sem texto junto' },
    'app/services/autonomia/agents/operate/responder.rb::Autonomia::Agents::Operate::Responder#post_reply!' =>
      { tipo: :fala_do_modelo, motivo: 'a resposta do modelo no turno' },
    'app/services/autonomia/agents/operate/responder_a_passagem.rb::Autonomia::Agents::Operate::ResponderAPassagem#post_reply!' =>
      { tipo: :fala_do_modelo, motivo: 'a resposta do modelo no turno aberto pela passagem de uma pessoa (#1630)' },
    'app/services/autonomia/agents/operate/responder_ao_evento.rb::Autonomia::Agents::Operate::ResponderAoEvento#post_reply!' =>
      { tipo: :fala_do_modelo, motivo: 'a resposta do modelo no turno acionado por um evento da cotação' },
    'app/services/autonomia/agents/operate/responder_ao_evento_da_garantia.rb::' \
    'Autonomia::Agents::Operate::ResponderAoEventoDaGarantia#post_reply!' =>
      { tipo: :fala_do_modelo, motivo: 'a resposta do modelo no turno acionado pelo lembrete de vencimento do seguro garantia (#3991)' },
    'app/services/autonomia/agents/operate/responder_depois_da_ligacao.rb::' \
    'Autonomia::Agents::Operate::ResponderDepoisDaLigacao#post_reply!' =>
      { tipo: :fala_do_modelo, motivo: 'a resposta do modelo no turno de depois da ligação com a agente de voz (#3606)' },
    'app/services/autonomia/agents/voz/ferramentas.rb::Autonomia::Agents::Voz::Ferramentas#postar_escrito' =>
      { tipo: :fala_do_modelo, motivo: 'o texto que o modelo da voz mandou por escrito durante a ligação (#3606)' },
    'app/services/autonomia/agents/operate/responder_ao_evento_da_viagem.rb::' \
    'Autonomia::Agents::Operate::ResponderAoEventoDaViagem#post_reply!' =>
      { tipo: :fala_do_modelo, motivo: 'a resposta do modelo no turno acionado pelo aviso de pagamento do seguro viagem (#3246b)' },
    'app/services/autonomia/agents/tools/async_publisher.rb::Autonomia::Agents::Tools::AsyncPublisher#build_message!' =>
      { tipo: :anexo_sem_texto, motivo: 'o arquivo da ferramenta (comparativo, proposta), sem legenda; privado com humano atribuído' },
    'app/services/autonomia/agents/tools/native/seguro_viagem/entrega_do_comparativo.rb::' \
    'Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo#criar' =>
      { tipo: :anexo_sem_texto, motivo: 'o comparativo da cotação de seguro viagem, em PDF, sem legenda (#3211)' },
    'app/services/autonomia/agents/tools/native/seguro_viagem/entrega_do_voucher.rb::' \
    'Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoVoucher#criar' =>
      { tipo: :anexo_sem_texto, motivo: 'o voucher do seguro viagem pago, em PDF da seguradora, sem legenda (#3246)' },
    'app/services/autonomia/agents/tools/native/seguro_auto/entrega_da_cotacao.rb::' \
    'Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao#criar' =>
      { tipo: :anexo_sem_texto, motivo: 'o PDF da cotação de seguro auto da Justos, sem legenda, antes da fala (#3273)' },
    'app/services/autonomia/agents/tools/native/seguro_garantia/entrega_da_minuta.rb::' \
    'Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta#postar!' =>
      { tipo: :anexo_sem_texto, motivo: 'a minuta do seguro garantia da Akad, em PDF, sem legenda, antes da fala (#3967)' },
    'app/services/autonomia/agents/tools/native/seguros_do_cliente/entrega_da_apolice.rb::' \
    'Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice#postar_o_pdf' =>
      { tipo: :anexo_sem_texto, motivo: 'o PDF da apólice que o cliente pediu, sem legenda, antes da fala (#4146)' },
    'app/services/autonomia/agents/tools/native/seguros_do_cliente/entrega_da_apolice.rb::' \
    'Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice#anotar' =>
      { tipo: :nota_privada, motivo: 'o PDF que o cliente pediu fora do WhatsApp saiu no WhatsApp dele, para a equipe (#4147)' },
    'app/services/autonomia/agents/tools/native/seguro_garantia/entrega_dos_documentos.rb::' \
    'Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDosDocumentos#criar' =>
      { tipo: :anexo_sem_texto, motivo: 'a apólice e os boletos do seguro garantia, em PDF, sem legenda, quando a Akad os gera (#3967)' },
    'app/services/autonomia/agents/tools/native/seguro_garantia/lembrete_de_vencimento.rb::' \
    'Autonomia::Agents::Tools::Native::SeguroGarantia::LembreteDeVencimento#criar' =>
      { tipo: :outro, motivo: 'o lembrete de vencimento do seguro garantia FORA da janela de 24 h do WhatsApp oficial: a Meta só ' \
                              'aceita modelo aprovado, de texto fixo, de utilidade; dentro da janela quem escreve é o modelo (#3991)' },
    'app/services/autonomia/agents/tools/nota_interna.rb::Autonomia::Agents::Tools::NotaInterna#criar' =>
      { tipo: :nota_privada, motivo: 'a nota da equipe no fecho da cotação' },
    'app/services/autonomia/agents/voz/aviso_a_equipe.rb::Autonomia::Agents::Voz::AvisoAEquipe#anotar' =>
      { tipo: :nota_privada, motivo: 'o motivo do pedido de pessoa na ligação, o combinado que depende da equipe e o cliente ' \
                                     'sem resposta depois da ligação, para a equipe (#3530, #3606)' },
    'app/services/autonomia/automacao/nota.rb::Autonomia::Automacao::Nota#criar' =>
      { tipo: :nota_privada, motivo: 'o aviso da automação à equipe, com menção, e a parada do anti-laço (#2414 F4)' },
    'app/services/autonomia/automacao/passo_de_email.rb::Autonomia::Automacao::PassoDeEmail#mandar' =>
      { tipo: :outro, motivo: 'o texto que o dono da conta escreveu no passo "email" da automação (#2414 G2), ao contato ' \
                              'pela caixa de e-mail da conta: nunca texto nosso; a receita de ramo não o usa' },
    'app/services/autonomia/automacao/passo_de_mensagem.rb::Autonomia::Automacao::PassoDeMensagem#mandar_aqui' =>
      { tipo: :outro, motivo: 'o texto que o dono da conta escreveu no passo "mensagem" da automação (#2414 F4), ou o que ' \
                              'o modelo escreveu no passo "escrever" (#2500 F7), na conversa do alvo, na nova (#2680) ou ' \
                              'na do número novo do contato (G43): nunca texto nosso; a receita de ramo não usa nenhum ' \
                              'dos dois' },
    'app/services/autonomia/automacao/passo_de_mensagem.rb::Autonomia::Automacao::PassoDeMensagem#mandar_modelo' =>
      { tipo: :outro, motivo: 'o modelo aprovado na Meta que o dono da conta escolheu no passo "mensagem", com os valores ' \
                              'que ele pôs em cada variável (#2468): nunca texto nosso' },
    'app/services/autonomia/insurance/nota_na_hora.rb::Autonomia::Insurance::NotaNaHora#criar' =>
      { tipo: :nota_privada, motivo: 'a falha da cotação sem execução nem passagem (rodadas, laço, proposta), para a equipe na hora' }
  }.freeze

  TIPOS = %i[nota_privada anexo_sem_texto fala_do_modelo outro].freeze

  module_function

  def pontos
    VarreduraDaReceita::Mensagem.pontos(VarreduraDaReceita.arquivos(RAIZES))
  end

  # -> o que falta na chamada para ela ser do tipo declarado, ou nil.
  def problema(ponto, tipo)
    case tipo
    when :nota_privada then 'sem private: true' unless ponto.private.is_a?(Prism::TrueNode)
    when :anexo_sem_texto then 'com content que não é nil nem vazio' unless sem_texto?(ponto.content)
    when :fala_do_modelo then fala_do_modelo(ponto)
    end
  end

  def sem_texto?(content)
    content.is_a?(Prism::NilNode) || (content.is_a?(Prism::StringNode) && content.unescaped.empty?)
  end

  def fala_do_modelo(ponto)
    return 'com content de texto literal' if ponto.content.nil? || literal?(ponto.content)

    'sem private: false' unless ponto.private.is_a?(Prism::FalseNode)
  end

  def literal?(nodo)
    nodo.is_a?(Prism::StringNode) || nodo.is_a?(Prism::InterpolatedStringNode) || nodo.is_a?(Prism::XStringNode)
  end
end

RSpec.describe 'R19: nenhum texto fixo ao cliente' do # rubocop:disable RSpec/DescribeClass
  let(:pontos) { TextoAoCliente.pontos }

  describe 'a varredura' do
    it 'todo ponto que cria mensagem está classificado' do
      soltos = pontos.reject { |ponto| TextoAoCliente::PONTOS.key?(ponto.chave) }

      expect(soltos).to be_empty, <<~MSG
        Ponto novo que cria mensagem numa conversa, sem classificação. Ao cliente só vai o que o modelo escreveu: texto
        nosso é nota privada à equipe, arquivo sai sem legenda. Classifique em TextoAoCliente::PONTOS:
        #{soltos.join("\n")}
      MSG
    end

    it 'toda classificação aponta para um ponto que existe' do
      expect(TextoAoCliente::PONTOS.keys - pontos.map(&:chave)).to be_empty
    end

    it 'a chamada é do tipo que a classificação diz' do
      errados = pontos.filter_map do |ponto|
        declarado = TextoAoCliente::PONTOS.fetch(ponto.chave, {})
        problema = TextoAoCliente.problema(ponto, declarado[:tipo])
        "#{ponto}: #{declarado[:tipo]} #{problema}" if problema
      end

      expect(errados).to be_empty
    end

    it 'cada classificação é de um tipo conhecido, com motivo' do
      TextoAoCliente::PONTOS.each_value do |declarado|
        expect(TextoAoCliente::TIPOS).to include(declarado[:tipo])
        expect(declarado[:motivo].to_s.strip).not_to be_empty
      end
    end

    # AUTOTESTE: a varredura enxerga as três formas de criar mensagem que existem hoje.
    it 'enxerga o MessageBuilder (e o LiteralMessageBuilder), messages.create! e messages.new' do
      chaves = pontos.map(&:chave)

      expect(pontos.size).to be >= TextoAoCliente::PONTOS.size
      expect(chaves).to include(end_with('NotaInterna#criar'), end_with('ReactionMaterializer#call'),
                                end_with('Responder#post_audio_reply!'), end_with('PassoDeMensagem#mandar_modelo'))
    end
  end

  # PROVA DE COMPORTAMENTO do anexo e da nota: a mensagem que o código cria de verdade.
  describe 'o que o código cria' do
    let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
    let(:inbox) { create(:inbox, account: account) }
    let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
    let(:agent_bot) { create(:agent_bot, account: account) }
    let(:agent) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'custom', status: :active, enabled: true,
                                       instruction: 'Atenda.')
    end
    let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
    let(:run) do
      Autonomia::Agents::ToolRun.open!(agent: agent, slug: 'consultar_cotacao', arguments: {},
                                       scope: { conversation_id: conversation.id, agent_inbox_id: agent_inbox.id })
    end

    around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

    def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing)
    def privadas = conversation.messages.reload.where(private: true)

    it 'o anexo: a mensagem pública tem o arquivo e content nil' do
      stub_arquivo
      run.promote!(expected_chunks: 0, notify_customer: false, expires_at: 3.minutes.from_now)

      resultado = Autonomia::Agents::Tools::AsyncPublisher.new(run: run).publish(arquivo_de_teste)

      mensagem = publicas.sole
      expect(resultado).to be_published
      expect(mensagem.content).to be_nil
      expect(mensagem.attachments.size).to eq(1)
    end

    it 'a nota: o texto nosso vai só em mensagem privada, e nenhuma pública nasce' do
      Autonomia::Agents::Tools::NotaInterna.postar(run, 'Seguradoras sem proposta: texto para a equipe.')

      expect(privadas.sole.content).to eq('Seguradoras sem proposta: texto para a equipe.')
      expect(publicas).to be_empty
    end
  end
end
