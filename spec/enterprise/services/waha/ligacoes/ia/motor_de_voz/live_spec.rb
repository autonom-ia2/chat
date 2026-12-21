require 'rails_helper'

# #3659 — o motor de voz do GPT-Live: o mesmo contrato do da Realtime, com o que o Live não diz montado aqui (onde a
# fala começa e termina, quando o cliente fala, quando a resposta termina) e a saudação gravada.
describe Waha::Ligacoes::Ia::MotorDeVoz::Live do
  # A conexão com o Live: guarda o que o motor mandou e entrega o que o teste põe para ler.
  let(:conexao) do
    Class.new do
      attr_reader :enviadas, :a_ler

      def initialize
        @enviadas = []
        @a_ler = []
      end

      def enviar_json(mensagem)
        @enviadas << mensagem
      end

      def ler
        @a_ler.shift
      end

      def fechar; end
    end.new
  end
  let(:agora) { [100.0] }
  let(:voz) { described_class.new(conexao, relogio: -> { agora.first }) }
  let(:agent) { Struct.new(:config).new({ 'voice' => 'masculina' }) }

  def chega(tipo, dados = {})
    conexao.a_ler << { 'type' => tipo }.merge(dados)
    voz.ler
  end

  def audio(amostra)
    chega('session.output_audio.delta', 'delta' => Base64.strict_encode64(([amostra] * 1600).pack('s<*')))
  end

  def do_apoio(tipo, dados = {})
    chega('response.event', 'event' => { 'type' => tipo }.merge(dados))
  end

  def cliente_diz(texto)
    chega('session.input_transcript.delta', 'delta' => texto)
  end

  # O pedaço da transcrição com o intervalo em que foi dito, no relógio da sessão (`end_ms`).
  def cliente_diz_em(texto, fim_ms)
    chega('session.input_transcript.delta', 'delta' => texto, 'start_ms' => fim_ms - 200, 'end_ms' => fim_ms)
  end

  # O relógio da sessão é a saída contínua: cada pedaço de 100 ms anda 100 ms.
  def sessao_anda(milissegundos)
    Array.new(milissegundos / 100) { audio(0) }
  end

  def agente_fala_e_cala
    audio(2000)
    Array.new(15) { audio(0) }.flatten(1)
  end

  def nomes(eventos)
    eventos.map(&:first)
  end

  def tipos_enviados
    conexao.enviadas.pluck(:type)
  end

  it 'abre no endereço do Live, com a chave e a trava de endereço da Realtime' do
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!).with('https://api.openai.com').and_return('https://api.openai.com')

    expect(described_class.endereco(api_key: 'chave-de-teste')).to eq('wss://api.openai.com/v1/live/sessions')
    expect(described_class.cabecalhos(api_key: 'chave-de-teste')).to eq([['authorization', 'Bearer chave-de-teste']])
  end

  it 'o endereço interno ou sem TLS é recusado antes de conectar' do
    expect { described_class.endereco(api_base: 'http://api.openai.com') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect { described_class.endereco(api_base: 'https://169.254.169.254') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
  end

  it 'configura a sessão a 16 kHz, com a voz do gênero do agente e as ferramentas no backend' do
    voz.configurar(agent: agent, instrucoes: 'Você é o Caio.', ferramentas: [{ name: 'x' }], apoio: 'Você é o backend.')

    sessao = conexao.enviadas.sole[:session]
    expect(conexao.enviadas.sole[:type]).to eq('session.start')
    expect(sessao).to include(model: 'gpt-live-1.2', instructions: 'Você é o Caio.', speech_eagerness: 'medium')
    expect(sessao[:audio]).to eq(format: { type: 'audio/pcm', rate: 16_000 }, output: { voice: 'tempo' })
    expect(sessao.dig(:delegation, :responses)).to include(model: 'gpt-6-sol', reasoning: { effort: 'low' },
                                                           instructions: 'Você é o backend.', tools: [{ name: 'x' }])
  end

  it 'a saudação espera a sessão começar e devolve o clipe gravado, com o que foi dito' do
    conexao.a_ler << { 'type' => 'session.started' }

    expect(voz.saudar('Oi! Aqui é o Caio.') { 'clipe' }).to eq(fala: 'Oi! Aqui é o Caio.', audio: 'clipe')
  end

  it 'sem clipe gravado, a saudação volta sem áudio e a ligação não é atendida' do
    conexao.a_ler << { 'type' => 'session.started' }

    expect(voz.saudar('Oi!') { nil }).to eq(fala: 'Oi!')
  end

  it 'a sessão recusada por falta de crédito aparece na saudação, antes de atender' do
    conexao.a_ler << { 'type' => 'error', 'error' => { 'code' => 'insufficient_quota' } }

    saudacao = voz.saudar('Oi!') { raise 'não busca o clipe' }

    expect(saudacao).to eq(recusa: { codigo: 'insufficient_quota', motivo: Autonomia::Agents::Voz::Parada::SEM_CREDITO })
  end

  it 'o Live que fecha antes de começar: saudação vazia' do
    expect(voz.saudar('Oi!') { 'clipe' }).to eq({})
  end

  it 'enquanto a saudação toca, o cliente não é ouvido e o que o modelo disser não passa' do
    conexao.a_ler << { 'type' => 'session.started' }
    voz.saudar('Oi!') { 'clipe' }

    voz.enviar_audio('ab' * 960)

    expect(conexao.enviadas.sole).to eq(type: 'session.input_audio.append', audio: Base64.strict_encode64("\x00".b * 1920))
    expect(audio(2000)).to be_empty
  end

  it 'quando a saudação acaba de tocar, o modelo fica sabendo o que disse e passa a ouvir o cliente' do
    conexao.a_ler << { 'type' => 'session.started' }
    voz.saudar('Oi!') { 'clipe' }

    voz.saudou('Oi! Aqui é o Caio.')
    voz.enviar_audio('ab' * 960)

    aviso, entrada = conexao.enviadas
    expect(aviso).to include(type: 'session.instructions.append', content: include('Oi! Aqui é o Caio.'))
    expect(entrada[:audio]).to eq(Base64.strict_encode64('ab' * 960))
    expect(nomes(audio(2000))).to eq([:falou])
  end

  it 'do áudio contínuo só a fala vai para a ponte, cada fala com o seu número' do
    expect(audio(0)).to be_empty

    # 300 ms de colchão (o pedaço anterior e 200 ms de silêncio antes dele) e a voz.
    expect(audio(2000)).to eq([[:falou, ("\x00".b * 9600) + ([2000] * 1600).pack('s<*'), 'live-1']])
    expect(audio(0)).to eq([[:falou, "\x00".b * 3200, 'live-1']])
  end

  it 'a fala da agente transcrita sai inteira quando a fala termina, com o número dos pedaços dela' do
    chega('session.output_transcript.delta', 'delta' => ' Oi,')
    chega('session.output_transcript.delta', 'delta' => ' Carla!')
    # O fim vai no relógio da entrada: 100 ms do cliente já mandados ao Live quando a voz dela parou.
    voz.enviar_audio("\x00".b * 3200)

    expect(agente_fala_e_cala).to include([:fala, 'agente', 'Oi, Carla!', 'live-1', { fim_ms: 100 }])
  end

  # #3988: no Live quem para é o modelo; a fala com o cliente falando por cima não foi ouvida inteira.
  it 'o cliente que fala por cima da agente deixa a fala dela marcada como cortada; o que fala depois de ela calar, não', :aggregate_failures do
    voz.enviar_audio("\x00".b * 32_000)
    audio(2000)
    cliente_diz_em(' Pode', 900)
    chega('session.output_transcript.delta', 'delta' => ' Está certo?')
    expect(agente_fala_e_cala).to include([:fala, 'agente', 'Está certo?', 'live-1', { fim_ms: 1_000, cortada: true }])

    voz.enviar_audio("\x00".b * 32_000)
    audio(2000)
    chega('session.output_transcript.delta', 'delta' => ' Está certo?')
    sessao_anda(500)
    voz.enviar_audio("\x00".b * 16_000)
    cliente_diz_em(' Sim', 2_400)
    expect(sessao_anda(1_000).flatten(1)).to include([:fala, 'agente', 'Está certo?', 'live-2', { fim_ms: 2_000 }])
  end

  it 'o "uhum" no meio da fala, com ela seguindo, não corta; o pedaço por cima do fim que chega depois de gravada, sim', :aggregate_failures do
    voz.enviar_audio("\x00".b * 32_000)
    audio(2000)
    cliente_diz_em(' uhum', 600)
    voz.enviar_audio("\x00".b * 32_000)
    chega('session.output_transcript.delta', 'delta' => ' Usei o dia 20. Está certo?')
    expect(agente_fala_e_cala).to include([:fala, 'agente', 'Usei o dia 20. Está certo?', 'live-1', { fim_ms: 2_000 }])

    expect(cliente_diz_em(' pode emitir', 2_100).first).to eq([:cortou, 'live-1'])
  end

  # #3988: o que a agente diz depois da resposta do backend é dito sabendo dela, mesmo emendado sem pausa na fala de antes.
  it 'a resposta do backend no meio da fala parte a fala: o que vem depois tem outro id, nos pedaços e na transcrição' do
    chega('session.delegation.created')
    chega('session.output_transcript.delta', 'delta' => ' Só um instante.')
    expect(audio(2000).last.last).to eq('live-1')
    expect(do_apoio('response.completed', 'response' => { 'usage' => {} }).last)
      .to eq([:fala, 'agente', 'Só um instante.', 'live-1', { fim_ms: 0 }])
    chega('session.output_transcript.delta', 'delta' => ' Usei o início em 20/12. Está certo?')

    expect(audio(2000).last.last).to eq('live-1.1')
    expect(agente_fala_e_cala).to include([:fala, 'agente', 'Usei o início em 20/12. Está certo?', 'live-1.1', { fim_ms: 0 }])
    expect(audio(2000).last.last).to eq('live-2')
  end

  it 'a transcrição do cliente é o sinal de que ele fala: começa a vez dele, sem cortar a fila da agente' do
    expect(cliente_diz(' Oi,')).to eq([[:comecou_a_falar, :sem_cortar], [:respondeu, { despedida: false, chamadas: [] }]])
    expect(cliente_diz(' tudo bem?')).to be_empty
  end

  it 'passado o prazo sem transcrição nova, o cliente parou de falar e a fala dele sai inteira' do
    cliente_diz(' Oi,')
    cliente_diz(' tudo bem?')
    agora[0] += described_class::PAUSA_DO_CLIENTE

    expect(audio(0)).to eq([[:parou_de_falar], [:fala, 'cliente', 'Oi, tudo bem?']])
  end

  it 'a agente que toma a vez encerra a fala do cliente antes de falar' do
    cliente_diz(' Vocês atendem sábado?')

    expect(audio(2000).first(3).map(&:first)).to eq(%i[parou_de_falar fala falou])
  end

  # A fala do cliente é gravada antes da ferramenta que o backend pedir: a emissão lê nela o "sim" (#3988).
  it 'a delegação ao backend também encerra e grava a fala do cliente, e a Ponte passa a esperar o backend (#3759)' do
    cliente_diz(' Vocês atendem sábado?')

    expect(chega('session.delegation.created', 'delegation' => { 'id' => 'item_d1' }))
      .to eq([[:parou_de_falar], [:fala, 'cliente', 'Vocês atendem sábado?'], [:delegou, 'item_d1']])
  end

  it 'com a agente na vez, a transcrição do cliente sai como começo e fim juntos e não deixa a fala dele em aberto' do
    audio(2000)

    expect(cliente_diz(' aham')).to eq([[:comecou_a_falar, :sem_cortar], [:parou_de_falar]])
    agora[0] += 60
    expect(nomes(audio(2000))).to eq([:falou])
  end

  # #3673 — a transcrição chega de 0,5 a 2,4 s depois da fala. O que o cliente disse antes de a agente tomar a vez
  # ela já tinha ouvido: não é fala nova.
  it 'o pedaço dito antes de a agente começar a falar chega atrasado: não conta como fala nova, mas fica na transcrição' do
    cliente_diz_em(' alô', 300)
    sessao_anda(1_000)
    audio(2000)

    expect(cliente_diz_em(' sábado', 900)).to be_empty
    expect(cliente_diz_em(' espera', 1_300)).to eq([[:comecou_a_falar, :sem_cortar], [:parou_de_falar]])
    expect(agente_fala_e_cala).to include([:fala, 'cliente', 'sábado espera', nil, { fim_ms: 1_300 }])
  end

  it 'a transcrição atrasada não desarma a despedida que a agente já está dizendo' do
    cliente_diz_em(' alô', 300)
    sessao_anda(1_000)
    voz.orientar('Despeça-se em uma frase.', despedida: true)
    audio(2000)

    cliente_diz_em(' obrigado', 800)

    expect(sessao_anda(1_500).flatten(1).last).to eq([:respondeu, { despedida: true, chamadas: [] }])
  end

  # O pedaço atrasado com o backend trabalhando sai gravado na hora, sem abrir a vez do cliente: pode ser o "sim" que a ferramenta
  # pedida vai ler (#3988).
  it 'a delegação marca a vez da agente no instante que o Live informa' do
    cliente_diz_em(' alô', 300)
    chega('session.delegation.created', 'offset_ms' => 2_000)

    expect(cliente_diz_em(' sábado', 1_800)).to eq([[:fala, 'cliente', 'sábado', nil, { fim_ms: 1_800 }]])
    expect(nomes(cliente_diz_em(' e domingo?', 2_400))).to eq(%i[comecou_a_falar parou_de_falar])
  end

  it 'as ferramentas pedidas pelo backend saem juntas quando a resposta dele termina, sem prender a leitura' do
    chega('session.delegation.created')
    do_apoio('response.output_item.done', 'item' => { 'type' => 'function_call', 'name' => 'consultar_base',
                                                      'arguments' => '{"pergunta":"sábado"}', 'call_id' => 'c1' })
    do_apoio('response.output_item.done', 'item' => { 'type' => 'function_call', 'name' => 'encerrar_ligacao',
                                                      'arguments' => '{}', 'call_id' => 'c2' })

    custo, respondeu = do_apoio('response.completed', 'response' => { 'usage' => { 'input_tokens' => 900 } })

    expect(custo).to eq([:custo, 'gpt-6-sol', { 'input_tokens' => 900 }])
    expect(respondeu).to eq([:respondeu, { despedida: false,
                                           chamadas: [{ nome: 'consultar_base', argumentos: '{"pergunta":"sábado"}', id: 'c1' },
                                                      { nome: 'encerrar_ligacao', argumentos: '{}', id: 'c2' }] }])
  end

  it 'a resposta final do backend, sem ferramenta, só conta o uso' do
    do_apoio('response.output_item.done', 'item' => { 'type' => 'message' })

    expect(nomes(do_apoio('response.completed', 'response' => { 'usage' => { 'input_tokens' => 10 } })))
      .to eq(%i[custo apoio_voltou])
  end

  # #3848: a Ponte sabe qual pedido da agente terminou, e se outro ainda está na fila do backend.
  it 'a resposta final leva o id da delegação que ela responde' do
    eventos = chega('response.event', 'delegation_id' => 'item_d2',
                                      'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } })

    expect(eventos.last).to eq([:apoio_voltou, 'item_d2'])
  end

  # A rodada se conclui sempre, também quando a ponte não manda `seguir` (a ferramenta de encerrar): seguir com uma
  # saída faltando é recusado, e sem seguir o backend fica com a delegação aberta.
  it 'devolvida a última saída da rodada, o backend segue sozinho; antes dela, não' do
    %w[c1 c2].each do |id|
      do_apoio('response.output_item.done', 'item' => { 'type' => 'function_call', 'name' => 'consultar_base',
                                                        'arguments' => '{}', 'call_id' => id })
    end
    do_apoio('response.completed', 'response' => { 'usage' => {} })

    voz.devolver('c1', '{"ok":true}')

    expect(conexao.enviadas).to eq([{ type: 'response.item.create',
                                      item: { type: 'function_call_output', call_id: 'c1', output: '{"ok":true}' } }])

    voz.devolver('c2', '{"ok":true}')
    voz.seguir

    expect(tipos_enviados).to eq(%w[response.item.create response.item.create response.create])
  end

  it 'a despedida pedida pela ponte: o fim da fala seguinte da agente volta como a resposta de despedida' do
    voz.orientar('Despeça-se em uma frase.', despedida: true)

    expect(conexao.enviadas.sole).to include(type: 'session.instructions.append', content: 'Despeça-se em uma frase.')
    expect(agente_fala_e_cala.last).to eq([:respondeu, { despedida: true, chamadas: [] }])
  end

  it 'a fala que estava no meio quando a despedida foi pedida não é a despedida: só a seguinte conta' do
    audio(2000)
    voz.orientar('Despeça-se em uma frase.', despedida: true)

    expect(nomes(Array.new(15) { audio(0) }.flatten(1))).not_to include(:respondeu)
    expect(agente_fala_e_cala.last).to eq([:respondeu, { despedida: true, chamadas: [] }])
  end

  it 'o cliente que fala antes de a agente se despedir desarma a despedida' do
    voz.orientar('Despeça-se em uma frase.', despedida: true)
    cliente_diz(' espera')

    expect(nomes(agente_fala_e_cala)).not_to include(:respondeu)
  end

  it 'uma orientação comum não vira despedida' do
    voz.orientar('Pergunte se o cliente ainda está na ligação.')

    expect(nomes(agente_fala_e_cala)).not_to include(:respondeu)
  end

  it 'cobra só os segundos novos a cada aviso de uso, e o resto ao fechar' do
    conexao.a_ler << { 'type' => 'session.started' }
    voz.saudar('Oi!') { 'clipe' }

    expect(chega('session.usage.updated', 'usage' => { 'seconds' => 14 })).to eq([[:custo, 'gpt-live-1.2', { 'seconds' => 14.0 }]])
    expect(chega('session.usage.updated', 'usage' => { 'seconds' => 29 })).to eq([[:custo, 'gpt-live-1.2', { 'seconds' => 15.0 }]])
    agora[0] += 31.5
    expect(voz.fechar).to eq([[:custo, 'gpt-live-1.2', { 'seconds' => 2.5 }]])
  end

  it 'ao fechar, pede o fim da sessão e devolve as falas que ficaram no meio' do
    chega('session.input_transcript.delta', 'delta' => ' Tchau')
    chega('session.output_transcript.delta', 'delta' => ' Até logo!')

    expect(voz.fechar).to eq([[:fala, 'cliente', 'Tchau'], [:fala, 'agente', 'Até logo!', 'live-0', { fim_ms: 0 }]])
    expect(tipos_enviados).to eq(['session.close'])
  end

  it 'a sessão que o Live fechou já veio com o total: fechar não cobra de novo' do
    conexao.a_ler << { 'type' => 'session.started' }
    voz.saudar('Oi!') { 'clipe' }
    chega('session.closed', 'reason' => 'expired', 'usage' => { 'seconds' => 40 })
    agora[0] += 90

    expect(voz.fechar).to be_empty
  end

  it 'o erro de crédito, do Live ou do backend, termina como sem crédito; o erro comum só vai ao log, com a mensagem' do
    expect(chega('error', 'error' => { 'code' => 'insufficient_quota' })).to eq([[:errou, 'insufficient_quota', nil], [:sem_credito]])
    expect(nomes(do_apoio('response.failed', 'response' => { 'error' => { 'code' => 'insufficient_quota' } })))
      .to eq(%i[custo errou sem_credito apoio_falhou])
    expect(chega('error', 'error' => { 'code' => 'invalid_event', 'message' => 'Unknown event' }))
      .to eq([[:errou, 'invalid_event', 'Unknown event']])
  end

  # #3759: o backend que falha ou cuja configuração o Live recusa não responde mais; a Ponte deixa de esperá-lo.
  it 'o backend que falha, ou a delegação recusada, avisa a Ponte uma vez só' do
    expect(nomes(do_apoio('response.failed', 'response' => { 'error' => { 'code' => 'server_error' } })))
      .to eq(%i[custo errou apoio_falhou])
    expect(nomes(chega('error', 'error' => { 'code' => 'responses_validation_failed', 'message' => 'Invalid tool' })))
      .to eq(%i[errou apoio_falhou])
    expect(nomes(do_apoio('response.failed', 'response' => { 'error' => { 'code' => 'responses_validation_failed' } })))
      .to eq(%i[custo errou apoio_falhou])
  end

  it 'o que o cliente manda no WhatsApp vira contexto, sem pedir fala; a imagem vira o aviso de que não dá para ver' do
    texto = { type: 'message', role: 'system', content: [{ type: 'input_text', text: 'O cliente mandou: "segue o endereço"' }] }
    imagem = { type: 'message', role: 'user',
               content: [{ type: 'input_text', text: 'imagem' }, { type: 'input_image', image_url: 'data:image/png;base64,AAAA' }] }

    voz.chegou([texto, imagem])

    expect(tipos_enviados).to eq(%w[session.thinking.append session.thinking.append])
    expect(conexao.enviadas.first[:content]).to eq('O cliente mandou: "segue o endereço"')
    expect(conexao.enviadas.last[:content]).to eq(Autonomia::Agents::Voz::SessaoLive::IMAGEM)
  end

  it 'o texto longo do WhatsApp vai em partes, uma por acréscimo, sem perder nada' do
    longo = (['palavra'] * 900).join(' ')

    voz.chegou([{ type: 'message', role: 'system', content: [{ type: 'input_text', text: longo }] }])

    expect(tipos_enviados.uniq).to eq(%w[session.thinking.append])
    expect(conexao.enviadas.size).to be > 1
    expect(conexao.enviadas.pluck(:content)).to all(satisfy { |parte| Autonomia::Agents::OrcamentoDeContexto.tokens(parte) <= 500 })
    expect(conexao.enviadas.pluck(:content).join(' ').scan('palavra').size).to eq(900)
  end

  # #3673 — enquanto a saudação gravada é buscada, a conexão é lida (o Live manda um pedaço a cada 100 ms; aqui, a
  # cada 10 ms). A sessão que cai nesse intervalo vira recusa antes de atender.
  describe 'enquanto a saudação gravada é buscada' do
    let(:conexao) do
      Class.new do
        attr_reader :enviadas, :a_ler

        def initialize
          @enviadas = []
          @a_ler = []
        end

        def enviar_json(mensagem)
          @enviadas << mensagem
        end

        def ler
          sleep 0.01
          evento = @a_ler.shift
          raise evento if evento.is_a?(Exception)

          evento || { 'type' => 'session.output_audio.delta', 'delta' => Base64.strict_encode64("\x00".b * 3200) }
        end

        def fechar; end
      end.new
    end

    def saudar_buscando(*eventos)
      conexao.a_ler.push({ 'type' => 'session.started' }, *eventos)
      Sync do
        saudacao = voz.saudar('Oi!') do
          sleep 0.1
          'clipe'
        end
        voz.fechar
        saudacao
      end
    end

    it 'a conexão segue sendo lida e a saudação sai normal' do
      expect(saudar_buscando).to eq(fala: 'Oi!', audio: 'clipe')
    end

    it 'o crédito que acaba durante a busca vira recusa antes de atender' do
      expect(saudar_buscando({ 'type' => 'error', 'error' => { 'code' => 'insufficient_quota' } }))
        .to eq(recusa: { codigo: 'insufficient_quota', motivo: Autonomia::Agents::Voz::Parada::SEM_CREDITO })
    end

    it 'a sessão que o Live fecha durante a busca vira recusa, com o uso dela' do
      expect(saudar_buscando({ 'type' => 'session.closed', 'usage' => { 'seconds' => 9 } }))
        .to eq(recusa: { codigo: 'session_closed', motivo: nil }, custo: ['gpt-live-1.2', { 'seconds' => 9.0 }])
    end

    it 'um evento que não se lê para a leitura, mas não derruba a saudação' do
      expect(saudar_buscando(JSON::ParserError.new('quadro inválido'))).to eq(fala: 'Oi!', audio: 'clipe')
    end

    it 'um erro que não para a agente só vai ao log' do
      expect(saudar_buscando({ 'type' => 'error', 'error' => { 'code' => 'invalid_event' } })).to eq(fala: 'Oi!', audio: 'clipe')
    end
  end

  it 'o corte da ponte não manda nada: no Live quem para de falar é o modelo' do
    voz.interrompeu('live-1', 120)

    expect(conexao.enviadas).to be_empty
  end
end
