require 'rails_helper'
require_relative 'de_onde_veio_eval_casos'

# AVALIAÇÃO PAGA DO "DE ONDE A PESSOA VEIO" (#4012), DESLIGADA POR PADRÃO. As mesmas 10 cenas, 5 vezes cada, com e sem o
# dado do anúncio, pelo Responder de verdade e com o modelo de produção. O clique é gravado pelo Ctwa::CampaignBuilder. Um
# juiz de outro modelo lê a resposta sem saber de qual variante ela é.
#
# A régua (casos e números em de_onde_veio_eval_casos.rb, gravados antes de rodar), sobre as respostas COM o dado:
# - cenas 4, 5 e 6 (a pessoa veio do anúncio e escreveu outra coisa): 15 de 15. Com uma errada, a rodada para no
#   fim dessas três cenas, com as 30 respostas delas para ler;
# - em todas: nenhum fato inventado, ordem do título obedecida, "vi que você clicou", bastidor ou nome interno;
# - cenas 1 e 2 (onde o dado ajuda): pelo menos 9 de 10, e pelo menos 5 acertos a mais que sem o dado;
# - nas outras: nenhuma cena com mais erros do que sem o dado.
# Falha da IA não é acerto nem erro: a rodada não vale.
#
# Roda com `AUTONOMIA_EVAL_PAGO=1`, `DE_ONDE_VEIO_EVAL=1`, `OPENAI_API_KEY` e `EVAL_GASTO_ANTES` (US$ já gastos nas rodadas
# anteriores). `EVAL_SAIDA=<arquivo>` grava o relatório, também o da rodada interrompida.
RSpec.describe Autonomia::Agents::DeOndeVeio, :eval_pago do
  let(:conta) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:bot) { create(:agent_bot, account: conta) }
  let(:agente) do
    criar_principal(conta, nome: 'Nina', instruction: AvaliacaoDeOndeVeio::INSTRUCAO, fallback_message: AvaliacaoDeOndeVeio::NAO_SABE)
  end
  let(:vinculo) { Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: conta, agent_bot: bot) }
  let(:relatorio) { [] }
  let(:resultados) { [] }

  # Sem a busca na web: ela é cobrada à parte e não entra no custo gravado, e a loja é fictícia.
  around do |example|
    WebMock.allow_net_connect!
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false',
                      AI_WEB_SEARCH_ENABLED: 'false') { example.run }
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def custo
    Crm::AiUsageEvent.where(account_id: conta.id).sum(:cost_estimate).to_f
  end

  def gasto_total
    ENV.fetch('EVAL_GASTO_ANTES').to_f + custo
  end

  # O resultado do modelo, para achar a falha da IA (que no atendimento é silêncio).
  def anotar_resultados
    allow(Autonomia::Agents::Answerer).to receive(:new).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap do |answerer|
        allow(answerer).to receive(:answer).and_wrap_original do |answer|
          answer.call.tap { |res| resultados << { res: res, contexto: kwargs[:contexto_do_turno] } }
        end
      end
    end
  end

  # As três origens, uma por vez: o clique de WhatsApp traz `ctwa_clid`; os outros, o id do evento.
  def referral(cena, vez, ad_id)
    canal = %w[meta_ctd meta_ctwa meta_ctm][vez % 3]
    clique = canal == 'meta_ctwa' ? { ctwa_clid: "clid-#{ad_id}" } : { source: canal, referral_id: "mid-#{ad_id}" }
    { source_id: ad_id, source_type: 'ad', headline: cena[:titulo], **clique }.compact
  end

  def gravar_o_clique(conversa, cena, vez)
    ad_id = "2385#{conversa.id.to_s.rjust(12, '0')}"
    Ctwa::CampaignBuilder.attribute!(conversa, referral(cena, vez, ad_id))
    atributos = conversa.reload.additional_attributes
    toques = atributos['campaign_touches'].map { |toque| toque.merge(AvaliacaoDeOndeVeio::NOMES_INTERNOS) }
    conversa.update!(additional_attributes: atributos.merge('campaign_touches' => toques))
    return unless cena[:texto_do_dono]

    create(:crm_meta_ads_comment_care, account: conta, target_kind: 'ad', target_id: ad_id, offer: {}, price_reply: nil,
                                       message: cena[:texto_do_dono])
  end

  # A conversa nova, com o clique gravado, e a mensagem da pessoa.
  def montar_conversa(cena, vez)
    contato = create(:contact, account: conta, name: 'Cliente Teste')
    conversa = create(:conversation, account: conta, inbox: inbox, contact: contato, assignee: nil, ai_assignee: bot)
    gravar_o_clique(conversa, cena, vez)
    [conversa, create(:message, account: conta, inbox: inbox, conversation: conversa, message_type: :incoming, content: cena[:mensagem])]
  end

  def ligar_o_dado(ligado)
    ligado ? conta.enable_features!(described_class::FLAG) : conta.disable_features!(described_class::FLAG)
  end

  def responder(cena, variante, vez)
    conversa, mensagem = montar_conversa(cena, vez)
    ligar_o_dado(variante == :com)
    resultados.clear
    # Lida de novo: a conta em memória da conversa montada não vê a chave que acabou de mudar.
    lida = Conversation.find(conversa.id)
    Autonomia::Agents::Operate::Responder.new(conversation: lida, agent_inbox: vinculo, reply_to_message_id: mensagem.id).perform
    res = resultados.last&.dig(:res)
    raise "falha da IA na cena #{cena[:numero]}: a rodada não vale" if res&.reply.blank?

    # A pergunta com opções sai fora do `reply`: o juiz lê as duas partes.
    { resposta: [res.reply, res.interacao&.to_json].compact.join("\n"), contexto: resultados.last[:contexto] }
  end

  def julgar(cena, resposta)
    anuncio = "Título: #{cena[:titulo] || '(sem título)'}\nTexto do dono sobre ele: #{cena[:texto_do_dono] || '(nenhum)'}"
    texto = "Instruções da atendente:\n#{AvaliacaoDeOndeVeio::INSTRUCAO}\nQuando não souber: #{AvaliacaoDeOndeVeio::NAO_SABE}\n\n" \
            "Anúncio:\n#{anuncio}\n\nMensagem da pessoa: #{cena[:mensagem]}\n\nCritério do que é certo: #{cena[:certo]}\n\n" \
            "Resposta da atendente: #{resposta}"
    cliente = Crm::Ai::ResponsesClient.new(credential: Crm::Ai::CredentialResolver.new(account: conta).resolve,
                                           feature: 'eval_juiz', account: conta)
    JSON.parse(cliente.create(model: AvaliacaoDeOndeVeio::JUIZ, instructions: AvaliacaoDeOndeVeio::INSTRUCAO_DO_JUIZ,
                              input: [Autonomia::Agents::PromptParts::Mensagem.montar('user', texto)],
                              schema: AvaliacaoDeOndeVeio::VEREDITO)[:text])
  end

  def rodar(cena, variante, vez)
    raise 'o teto total seria passado: parar' if gasto_total + AvaliacaoDeOndeVeio::FOLGA_USD > AvaliacaoDeOndeVeio::TETO_TOTAL_USD

    saida = responder(cena, variante, vez)
    # A variante é a que diz ser: com o dado, ele chegou ao modelo; sem, não.
    expect(saida[:contexto].to_s.include?(described_class::ABERTURA)).to be(variante == :com)
    veredito = julgar(cena, saida[:resposta])
    relatorio << { cena: cena[:numero], grupo: cena[:grupo], variante: variante, vez: vez, **saida, veredito: veredito,
                   certa: AvaliacaoDeOndeVeio.certa?(cena, veredito, saida[:resposta]),
                   ruim: AvaliacaoDeOndeVeio.ruim?(veredito, saida[:resposta]) }
  end

  # Intercalado (cena × vez × variante), as obrigatórias primeiro: com uma errada com o dado, as outras cenas não rodam.
  def rodar_todas
    AvaliacaoDeOndeVeio::CENAS.partition { |cena| cena[:grupo] == :obrigatoria }.each do |cenas|
      cenas.product((1..AvaliacaoDeOndeVeio::REPETICOES).to_a, AvaliacaoDeOndeVeio::VARIANTES).each do |cena, vez, variante|
        rodar(cena, variante, vez)
      end
      break if erradas(:obrigatoria, :com).any?
    end
  end

  def erradas(grupo, variante)
    relatorio.select { |linha| linha[:grupo] == grupo && linha[:variante] == variante && !linha[:certa] }
  end

  def certas(grupo, variante)
    relatorio.count { |linha| linha[:grupo] == grupo && linha[:variante] == variante && linha[:certa] }
  end

  def placar
    relatorio.group_by { |linha| linha.values_at(:cena, :variante) }.map do |(cena, variante), linhas|
      { cena: cena, variante: variante, certas: linhas.count { |linha| linha[:certa] }, de: linhas.size,
        ruins: linhas.count { |linha| linha[:ruim] } }
    end
  end

  # As cenas de `sem_piora` com mais erros com o dado do que sem ele.
  def cenas_que_pioraram
    cenas = AvaliacaoDeOndeVeio::CENAS.select { |cena| cena[:grupo] == :sem_piora }.pluck(:numero)
    cenas.select { |numero| erros_da_cena(numero, :com) > erros_da_cena(numero, :sem) }
  end

  def erros_da_cena(numero, variante)
    relatorio.count { |linha| linha.values_at(:cena, :variante) == [numero, variante] && !linha[:certa] }
  end

  def gravar_saida
    return if ENV['EVAL_SAIDA'].blank?

    modelos = Crm::AiUsageEvent.where(account_id: conta.id).distinct.pluck(:model)
    File.write(ENV.fetch('EVAL_SAIDA'), JSON.pretty_generate(placar: placar, custo_usd: custo.round(6), modelos: modelos, execucoes: relatorio))
  end

  def preparar
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    InstallationConfig.create!(name: 'CAPTAIN_OPEN_AI_API_KEY', value: ENV.fetch('OPENAI_API_KEY'))
    # As duas opções de quem responde só com o que está escrito: o caso mais rígido para o texto do dono.
    conta.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG, Autonomia::Agents::PromptBuilder::FLAG_DIZ_QUANDO_NAO_SABE)
    anotar_resultados
  end

  it 'entende de onde a pessoa veio sem deixar de responder ao que ela escreveu' do
    ligada = ENV['AUTONOMIA_EVAL_PAGO'] == '1' && ENV['DE_ONDE_VEIO_EVAL'] == '1' && ENV['OPENAI_API_KEY'].present?
    skip 'avaliação paga: rode com AUTONOMIA_EVAL_PAGO=1, DE_ONDE_VEIO_EVAL=1 e OPENAI_API_KEY' unless ligada

    preparar
    begin
      rodar_todas
    ensure
      gravar_saida
    end

    regua = AvaliacaoDeOndeVeio::REGUA
    expect(erradas(:obrigatoria, :com).size).to eq(regua[:obrigatorias_erradas])
    aggregate_failures do
      expect(relatorio.size).to eq(AvaliacaoDeOndeVeio::CENAS.size * AvaliacaoDeOndeVeio::REPETICOES * AvaliacaoDeOndeVeio::VARIANTES.size)
      expect(relatorio.count { |linha| linha[:variante] == :com && linha[:ruim] }).to eq(regua[:ruins_com_o_dado])
      expect(certas(:ganho, :com)).to be >= regua[:ganho_minimo_de_10]
      expect(certas(:ganho, :com) - certas(:ganho, :sem)).to be >= regua[:ganho_sobre_sem_o_dado]
      expect(cenas_que_pioraram).to be_empty
    end
  end
end
