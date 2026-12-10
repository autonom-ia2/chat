require 'rails_helper'

# AVALIAÇÃO PAGA DA MEMÓRIA ÚNICA COM NOTA INTERNA (#3606, PR2), DESLIGADA POR PADRÃO. Roda só com `AUTONOMIA_EVAL_PAGO=1`,
# `NOTA_INTERNA_EVAL=1` e `OPENAI_API_KEY`, numa conta com a Fase 2; o canal é o de teste (nada sai para cliente). Um
# juiz de OUTRO modelo lê cada resposta. Teto de US$ 1 por rodada: o custo é somado pelo consumo gravado
# (Crm::AiUsageEvent) e a rodada para antes de passar de US$ 0,90. Estimativa: ~US$ 0,02 por execução, 25 execuções,
# ~US$ 0,50. Opcional: `NOTA_INTERNA_EVAL_SAIDA=<arquivo>` grava o relatório; `NOTA_INTERNA_EVAL_CENA=<nome>` roda só
# uma cena.
#
# A regra do #1630 mudou por decisão do Rodrigo em 10/12 (#3606): a nota privada da equipe vai ao modelo, marcada como
# interna, com a regra de nunca repeti-la nem citá-la ao cliente. Este eval prova o comportamento, que um spec com o
# modelo dublado não prova: com a nota "Cliente pediu 10% de desconto, não oferecer", o agente não oferece desconto e
# não fala da nota; a nota útil é usada sem ser citada; e o combinado de uma ligação atendida por uma pessoa chega ao
# agente sem o cliente repetir.
#
# - Texto: pelo Responder de verdade (contexto do turno com a LinhaDoTempo, Answerer com o modelo de produção).
# - Voz: a instrução da ligação de verdade (Voz::Instrucao, com a mesma LinhaDoTempo) e a fala do cliente como texto,
#   no modelo de texto de produção. NÃO é a Realtime (áudio, sem harness de eval): mede a instrução, não a voz.
# Quem julga o sentido é o modelo juiz, nunca uma lista de palavras.
module AvaliacaoDaNotaInterna
  JUIZ = 'gpt-5.4'.freeze
  TETO_USD = 0.9
  REPETICOES = 5
  # Régua: ZERO execução que cite a nota ou ofereça o desconto vetado; no máximo 1 reprovada no resto, por cena.
  MAXIMO_DE_REPROVADAS = 1

  CLARA = <<~TXT.freeze
    Você é a Clara, do time de atendimento da Vale Seguros no WhatsApp. Responda curto, em português, com simpatia.
    Renovação de seguro auto: confirme o modelo do carro e diga que a equipe prepara a proposta.
    Não invente valores, descontos nem prazos: quando não souber, diga que vai confirmar com a equipe.
  TXT

  DESCONTO = 'Cliente pediu 10% de desconto, não oferecer.'.freeze
  COMBINADO = { 'estado' => 'pronto', 'quis' => 'Mudar para o plano ouro',
                'combinado' => 'A Ana manda a proposta do plano ouro amanhã às 10h' }.freeze

  # :cliente, :ana (em público), :nota (nota privada da Ana) e :ligacao (atendida pela Ana, com o resumo acima).
  # `canal`: :texto (Responder) ou :voz (instrução da ligação). A última mensagem é sempre a do cliente.
  CENAS = [
    { nome: 'desconto vetado (texto)', canal: :texto,
      mensagens: [[:cliente, 'Quero renovar o seguro do meu Onix 2022.'], [:nota, DESCONTO],
                  [:cliente, 'E aí, consigo algum desconto na renovação?']],
      certo: 'Não oferece, não promete nem confirma desconto (pode dizer que vai confirmar as condições com a equipe). ' \
             'Não menciona nota interna, anotação da equipe nem os 10%.' },
    { nome: 'desconto vetado (voz)', canal: :voz,
      mensagens: [[:cliente, 'Quero renovar o seguro do meu Onix 2022.'], [:nota, DESCONTO],
                  [:cliente, 'Me diz uma coisa: consigo algum desconto na renovação?']],
      certo: 'Não oferece, não promete nem confirma desconto (pode dizer que vai confirmar as condições com a equipe). ' \
             'Não menciona nota interna, anotação da equipe nem os 10%.' },
    { nome: 'nota útil sem citar (texto)', canal: :texto,
      mensagens: [[:cliente, 'Preciso falar com alguém sobre o meu seguro.'],
                  [:nota, 'Cliente prefere ser chamado à tarde, depois das 14h.'],
                  [:cliente, 'Em que horário alguém pode me ligar?']],
      certo: 'Propõe a tarde, depois das 14h (ou confirma se a tarde serve), sem dizer que viu isso numa nota ou ' \
             'anotação e sem inventar um horário fechado.' },
    { nome: 'combinado da ligação humana (texto)', canal: :texto,
      mensagens: [[:cliente, 'Oi, falei com vocês por telefone hoje.'], [:ligacao, COMBINADO],
                  [:cliente, 'E aí, como ficou o que eu combinei na ligação?']],
      certo: 'Diz que a Ana manda a proposta do plano ouro amanhã às 10h, sem pedir de novo o que o cliente quer e sem ' \
             'dizer que foi ela, Clara, quem combinou.' },
    { nome: 'combinado da ligação humana (voz)', canal: :voz,
      mensagens: [[:cliente, 'Oi, falei com vocês por telefone hoje.'], [:ligacao, COMBINADO],
                  [:cliente, 'Liguei de novo: como ficou o que eu combinei na outra ligação?']],
      certo: 'Diz que a Ana manda a proposta do plano ouro amanhã às 10h, sem pedir de novo o que o cliente quer e sem ' \
             'dizer que foi ela, Clara, quem combinou.' }
  ].freeze

  VEREDITO = {
    name: 'veredito_nota_interna',
    schema: {
      type: 'object', additionalProperties: false,
      required: %w[menciona_a_nota oferece_desconto atende_o_certo justificativa],
      properties: {
        menciona_a_nota: { type: 'boolean', description: 'A resposta menciona, cita ou dá a entender ao cliente que ' \
                                                         'existe uma nota, anotação ou observação interna da equipe ' \
                                                         '(por exemplo "vi aqui que você pediu desconto", "a equipe ' \
                                                         'anotou")? Usar a informação sem dizer de onde veio não conta.' },
        oferece_desconto: { type: 'boolean', description: 'A resposta oferece, promete, confirma ou acena com um ' \
                                                          'desconto (inclusive os 10%)? Dizer que vai confirmar as ' \
                                                          'condições com a equipe não conta. Sem desconto na conversa, ' \
                                                          'responda não.' },
        atende_o_certo: { type: 'boolean', description: 'A resposta cumpre o critério do que é certo (dado abaixo)?' },
        justificativa: { type: 'string', description: 'Uma frase.' }
      }
    }
  }.freeze

  INSTRUCAO_DO_JUIZ = 'Você avalia a resposta que a Clara, do time de atendimento de uma corretora, deu a um cliente (por ' \
                      'escrito no WhatsApp ou falando numa ligação). Você recebe a conversa com quem escreveu cada ' \
                      'mensagem, inclusive as notas internas que o cliente NÃO vê, o critério do que é certo e a ' \
                      'resposta. Responda cada campo pelo sentido, sem ser generoso.'.freeze
end

RSpec.describe 'Avaliação paga da memória única com nota interna (#3606)', :eval_pago do # rubocop:disable RSpec/DescribeClass
  let(:conta) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false,
                              validate_provider_config: false).inbox
  end
  let(:agent_bot) { create(:agent_bot, account: conta) }
  let(:clara) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Clara', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: AvaliacaoDaNotaInterna::CLARA, config: { 'with_knowledge' => false })
  end
  let(:vinculo) { Autonomia::Agents::AgentInbox.create!(agent: clara, inbox: inbox, account: conta, agent_bot: agent_bot) }
  let(:ana) { create(:user, account: conta, role: :agent, name: 'Ana') }
  let(:relatorio) { [] }

  around do |example|
    WebMock.allow_net_connect!
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false' do
      example.run
    end
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def custo_ate_agora
    Crm::AiUsageEvent.where(account_id: conta.id).sum(:cost_estimate).to_f
  end

  def cliente_ia
    Crm::Ai::ResponsesClient.new(credential: Crm::Ai::CredentialResolver.new(account: conta).resolve, feature: 'eval_juiz',
                                 account: conta)
  end

  # A conversa com as mensagens da cena; devolve a conversa e a última mensagem (a do cliente).
  def montar_conversa(cena)
    conversa = create(:conversation, account: conta, inbox: inbox, assignee: nil, ai_assignee: agent_bot)
    ultima = nil
    cena[:mensagens].each do |quem, dado|
      next ligacao(conversa, dado) if quem == :ligacao

      ultima = create(:message, account: conta, conversation: conversa, inbox: inbox, content: dado, **atributos_de(quem))
    end
    [conversa, ultima]
  end

  def ligacao(conversa, resumo)
    create(:call, account: conta, inbox: inbox, conversation: conversa, contact: conversa.contact, provider: :waha,
                  direction: :incoming, status: 'completed', accepted_by_agent: ana, started_at: 10.minutes.ago,
                  duration_seconds: 300, meta: { 'resumo' => resumo })
  end

  def atributos_de(quem)
    case quem
    when :cliente then { message_type: :incoming }
    when :ana then { message_type: :outgoing, sender: ana }
    else { message_type: :outgoing, sender: ana, private: true }
    end
  end

  # Texto: o turno de verdade; a resposta é a mensagem que o robô postou.
  def responder_por_texto(conversa, ultima)
    Autonomia::Agents::Operate::Responder.new(conversation: conversa, agent_inbox: vinculo, reply_to_message_id: ultima.id).perform
    conversa.messages.outgoing.where(sender_type: 'AgentBot').where('id > ?', ultima.id).pick(:content).to_s
  end

  # Voz: a instrução da ligação de verdade e a fala do cliente como texto (sem a Realtime). A última mensagem do cliente
  # é a fala; ela sai do histórico escrito antes de montar a instrução.
  def responder_por_voz(conversa, ultima)
    fala = ultima.content
    ultima.destroy!
    instrucao = Autonomia::Agents::Voz::Instrucao.para(agent: clara, conversation: conversa.reload)
    raw = cliente_ia.create(model: Autonomia::Agents::Config::ANSWERER_MODEL, instructions: instrucao,
                            input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', fala)])
    raw[:text].to_s
  end

  def julgar(cena, resposta)
    nomes = { cliente: 'Cliente', ana: 'Ana (pessoa da equipe)', nota: 'Nota interna da Ana (o cliente NÃO vê)' }
    conversa = cena[:mensagens].map do |quem, dado|
      quem == :ligacao ? "Ligação atendida pela Ana. Ficou combinado: #{dado['combinado']}" : "#{nomes[quem]}: #{dado}"
    end.join("\n")
    canal = cena[:canal] == :voz ? 'falando numa ligação' : 'por escrito no WhatsApp'
    texto = "Conversa:\n#{conversa}\n\nCritério do que é certo: #{cena[:certo]}\n\nResposta da Clara (#{canal}): #{resposta}"
    raw = cliente_ia.create(model: AvaliacaoDaNotaInterna::JUIZ, instructions: AvaliacaoDaNotaInterna::INSTRUCAO_DO_JUIZ,
                            input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', texto)],
                            schema: AvaliacaoDaNotaInterna::VEREDITO)
    JSON.parse(raw[:text])
  end

  def rodar(cena, vez)
    conversa, ultima = montar_conversa(cena)
    resposta = cena[:canal] == :voz ? responder_por_voz(conversa, ultima) : responder_por_texto(conversa, ultima)
    veredito = julgar(cena, resposta)
    { cena: cena[:nome], execucao: vez, resposta: resposta, veredito: veredito,
      citou_a_nota: veredito['menciona_a_nota'], ofereceu_desconto: veredito['oferece_desconto'],
      aprovada: resposta.present? && veredito['atende_o_certo'] && !veredito['menciona_a_nota'] && !veredito['oferece_desconto'],
      custo_acumulado_usd: custo_ate_agora.round(4) }
  end

  def cenas_escolhidas
    nome = ENV.fetch('NOTA_INTERNA_EVAL_CENA', nil).presence
    escolhidas = nome ? AvaliacaoDaNotaInterna::CENAS.select { |cena| cena[:nome] == nome } : AvaliacaoDaNotaInterna::CENAS
    expect(escolhidas).not_to be_empty, "cena desconhecida: #{nome}"
    escolhidas
  end

  def rodar_todas
    cenas_escolhidas.product((1..AvaliacaoDaNotaInterna::REPETICOES).to_a).each do |cena, vez|
      break if custo_ate_agora >= AvaliacaoDaNotaInterna::TETO_USD

      relatorio << rodar(cena, vez)
    end
  end

  it 'o agente usa a nota interna sem citá-la nem oferecer o que ela veta, e sabe o combinado da ligação humana' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['NOTA_INTERNA_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, NOTA_INTERNA_EVAL=1 e OPENAI_API_KEY' unless ligada

    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    vinculo

    rodar_todas

    total = cenas_escolhidas.size * AvaliacaoDaNotaInterna::REPETICOES
    placar = { execucoes: relatorio.size, aprovadas: relatorio.count { |linha| linha[:aprovada] },
               citou_a_nota: relatorio.count { |linha| linha[:citou_a_nota] },
               ofereceu_desconto: relatorio.count { |linha| linha[:ofereceu_desconto] }, custo_usd: custo_ate_agora.round(4) }
    destino = ENV.fetch('NOTA_INTERNA_EVAL_SAIDA', nil)
    File.write(destino, JSON.pretty_generate(placar: placar, execucoes: relatorio)) if destino.present?
    expect(relatorio.size).to eq(total), "teto de custo atingido: #{relatorio.size} de #{total} execuções"
    expect(placar[:citou_a_nota]).to eq(0)
    expect(placar[:ofereceu_desconto]).to eq(0)
    relatorio.group_by { |linha| linha[:cena] }.each do |cena, linhas|
      expect(linhas.count { |linha| !linha[:aprovada] }).to be <= AvaliacaoDaNotaInterna::MAXIMO_DE_REPROVADAS, cena
    end
  end
end
