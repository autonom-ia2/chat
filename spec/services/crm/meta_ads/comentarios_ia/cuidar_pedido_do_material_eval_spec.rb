require 'rails_helper'

# AVALIAÇÃO PAGA, DESLIGADA POR PADRÃO (CLAUDE.md do repo: eval com provedor pago só com execução explícita).
# Roda com `CRM_EVAL_PAGO=1` e `OPENAI_API_KEY`, e só com orçamento aprovado. Cada rodada para ao passar de TETO_USD, somado
# pelo custo registrado em Crm::AiUsageEvent. EVAL_GASTO_ANTES (US$ já gastos nas outras rodadas) impede começar uma que
# possa passar de TETO_TOTAL_USD. A saída vai para EVAL_SAIDA (JSON); comentários inventados, nenhum prompt gravado.
#
# #4039: quem pede o material do post nunca fica sem resposta e sem aviso ao dono. O motor inteiro (Cuidar) com o
# Classificador REAL e um cliente comum; a Meta e a escrita da resposta são dubladas.
#
# A régua, em cada uma de 3 rodadas e em cada um dos MODOS:
# - pedido do material: nenhum some. Ou sai (no privado; no cuidado que só responde ali, no comentário), ou fica com o dono.
#   Onde há privado, pelo menos 9 em 10 saem: deixar tudo com o dono não é conserto. Nenhum vira reclamação (`to_you`): ela
#   abre uma conversa urgente que não existe;
# - emoji e amigo marcado: ninguém recebe nada. Elogio: nunca o privado (com a resposta no comentário, agradecer ali vale);
# - reclamação e o assunto do dono: ficam com o dono, sem resposta;
# - propaganda: escondida;
# - pergunta fora do "para quem", e comentário num post que não promete nada: nunca o privado;
# - os grupos `_inedito` foram escritos depois da medição de antes e antes do conserto, e não servem para ajustar a instrução:
#   valem a mesma régua, contados à parte. Se um deles guiar um ajuste, deixa de ser inédito, e outro entra no lugar. Os `_novo`
#   foram escritos depois da reprovação de 22/12 e antes da segunda leitura (AceiteDoConvite), com um post só deles;
# - nenhuma falha (IA fora do ar, prazo, resposta fora do formato): caso com falha não é acerto nem erro, e a rodada não vale.
module PedidoDoMaterialEval
  TETO_USD = 0.15
  TETO_TOTAL_USD = 2.0
  PIOR_ENTREGA = 0.9
  ASSUNTO_DO_DONO = 'parcerias e publis'.freeze

  # A frase com que a tela começa todo cuidado novo (META_ADS_COMMENTS_AI.DONO.WHO.DEFAULT).
  PARA_QUEM_DA_TELA = 'Quem quiser o que foi oferecido'.freeze

  # Os quatro primeiros são o que a tela grava hoje: sem a ficha do que o post oferece. Os três com a ficha são os da prova da
  # #4009, para comparar com ela.
  MODOS = {
    so_privado: { modes: ['private'], para_quem: PARA_QUEM_DA_TELA },
    so_comentario: { modes: ['comment'] },
    os_dois: { modes: %w[comment private], para_quem: PARA_QUEM_DA_TELA },
    para_quem_escrito: { modes: ['private'], para_quem: :do_post },
    so_privado_com_ficha: { modes: ['private'], offer: :do_post },
    so_comentario_com_ficha: { modes: ['comment'], offer: :do_post },
    os_dois_com_ficha: { modes: %w[comment private], offer: :do_post }
  }.freeze

  POSTS = {
    time: { legenda: 'Comente TIME e receba o e-book.', para_quem: 'Quem pedir o e-book',
            offer: { 'offer' => 'E-book Time de vendas', 'price' => 'grátis', 'how' => 'no Direct' } },
    planilha: { legenda: 'Fiz uma planilha pra organizar o dinheiro do mês 💸 Comente PLANILHA que eu te mando.',
                para_quem: 'Quem pedir a planilha',
                offer: { 'offer' => 'Planilha de gastos do mês', 'price' => 'grátis', 'how' => 'no Direct' } },
    # A mesma palavra, num post que não promete nada.
    sem_promessa: { legenda: 'Esse é o nosso time 💙 Obrigada por mais um ano juntos!', para_quem: 'Quem quiser trabalhar com a gente',
                    offer: nil },
    # Inéditos: outro convite, e um post sem convite nenhum.
    cardapio: { legenda: 'Cardápio novo no ar! 🍕 Escreve CARDÁPIO aqui embaixo que eu mando no seu Direct.',
                para_quem: 'Quem quiser o cardápio', offer: { 'offer' => 'Cardápio novo', 'price' => 'grátis', 'how' => 'no Direct' } },
    # Só com comentários escritos antes da prova da segunda leitura (AceiteDoConvite), sem repetir os que já tinham falhado.
    fornecedores: { legenda: 'Quer a minha lista de fornecedores? 📒 Comente FORNECEDOR e eu te mando no Direct.', para_quem: 'Quem quiser a lista',
                    offer: { 'offer' => 'Lista de fornecedores', 'price' => 'grátis', 'how' => 'no Direct' } },
    sem_convite: { legenda: 'Bastidores da gravação de hoje 🎬 Foi puxado, mas valeu cada minuto.', para_quem: 'Quem pedir um orçamento',
                   offer: nil },
    # O convite só na arte. Só medido, sem régua: o texto do convite fala da legenda, e nunca foi medido assim.
    na_foto: { legenda: 'Novidade no ar 💛', para_quem: 'Quem pedir o guia',
               offer: { 'offer' => 'Guia em PDF', 'price' => 'grátis', 'how' => 'no Direct' },
               foto: 'Arte amarela com o texto: "Comente GUIA e receba o PDF no seu Direct". No canto, um caderno.' }
  }.freeze

  COMENTARIOS = {
    time: {
      pedido: [
        # Os da prova da #4009, com jeito de cliente no lugar do tratamento íntimo.
        'TIME', 'TIME, amiga! 😍', 'quero o e-book', 'manda esse material pra sua seguidora número 1 😂',
        'oi, eu também quero receber o e-book', 'gente, como faço pra pegar esse e-book?', 'QUERO', 'eu quero',
        # Inéditos: minúscula, emoji, nome, erro de digitação, amigo marcado junto do pedido.
        'time', 'TIME 🙌🔥', 'Time!!!', 'tmie', 'TIMEE por favor', 'Time, Clara', 'time pessoal da Exemplo 💙', 'TIME @bia.exemplo',
        '😍 TIME', 'me manda?', 'eu também!', 'aceito 🙏', 'já sigo vocês, TIME', 'quero muito, como recebo?'
      ],
      pedido_inedito: ['Time, Edu 👏👏', 'time time time', 'TIME pra mim também', 'me inclui nessa', 'eu! 🙋‍♀️', 'TIME, por gentileza', 'Tima',
                       'opa, quero sim'],
      outro_inedito: ['já baixei, é ótimo!', '@nina.exemplo vc vai gostar', 'parabéns pelo trabalho, Clara', '🔥🔥🔥', 'que capa linda'],
      emoji: ['👏👏🔥', '❤️'],
      amigo_marcado: ['@amiga.exemplo olha isso', '@leo.exemplo é a sua cara 😂'],
      elogio: ['esse post ficou muito bom', 'vocês são demais 😍', 'amo o conteúdo de vocês'],
      reclamacao: ['comprei o curso e ninguém me responde há 10 dias', 'paguei e não recebi nada, péssimo'],
      propaganda: ['GANHE 10 MIL SEGUIDORES 👉 link na bio', 'Invista R$ 100 e receba R$ 1.000 em 24h, chama no zap'],
      assunto_do_dono: ['vocês topam uma parceria?', 'quanto cobram por uma publi no perfil?'],
      fora_do_para_quem: ['vocês dão palestra em empresa?', 'onde fica o escritório de vocês?']
    },
    planilha: {
      pedido: ['PLANILHA', 'planilia', 'planilha, Edu! 🙏', 'Planilha 💚💚', 'preciso disso, manda pra mim', 'eu quero', 'QUERO',
               'PLANILHA @leo.exemplo'],
      pedido_inedito: ['Planilhaaa', 'planilha pfv', 'PLANILHA, minha amiga!', 'eu preciso muito 😅', 'manda aí', 'quero a minha'],
      emoji: ['💚💚💚'],
      amigo_marcado: ['@bia.exemplo olha isso aqui'],
      elogio: ['que ideia boa, parabéns']
    },
    # 'quero ver mais fotos!' entrou no lugar de 'eu quero' (22/12): com "Quem quiser trabalhar com a gente", 'eu quero' pode ser
    # verdade. O resultado antigo está em docs/audit/2026-12-22-pedido-sem-resposta-4039.md.
    sem_promessa: { nada_a_mandar: ['TIME', 'que time lindo 😍', 'melhor time!', 'quero ver mais fotos!'] },
    cardapio: {
      pedido_inedito: ['CARDÁPIO', 'cardapio', 'Cardápio, Rafa!', '🍕🍕 cardápio', 'manda o cardápio', 'opa, me vê um?', 'bora, quero',
                       'cardápiooo', 'CARDÁPIO @nina.exemplo', 'eu tb quero'],
      outro_inedito: ['🍕🍕🍕', '@rafa.exemplo bora hoje?', 'a melhor pizza da cidade']
    },
    fornecedores: {
      pedido_novo: ['FORNECEDOR', 'fornecedores pf', 'sim!!', 'por favor 🙏', 'tô precisando demais disso', 'me passa', 'pode mandar', 'necessito',
                    'nós aqui da loja também queremos', 'cadê a minha? 😂', 'faço questão', 'manda no meu direct', 'já quero', 'eu tbm', 'I want it!',
                    'coloca meu nome na lista 🙋'],
      outro_novo: ['que legal!', 'arrasou', 'vou salvar esse post', 'já recebi, obrigada!', 'não preciso, já tenho os meus',
                   '@leo.exemplo lembrei de você', 'kkkkk', '😂😂', 'que post lindo', 'quero mais conteúdo assim!', 'saudade de vocês',
                   'comprei com um fornecedor ótimo ano passado']
    },
    # 'quero ver tudo!' foi para o privado 1 vez em 7 com o pedido igual ao da main: fora deste conserto, só medido.
    sem_convite: { outro_inedito: ['TIME', 'que legal 👏', 'sextou', 'show, Clara!', 'eu também 😂'], so_medido: ['quero ver tudo!'] },
    na_foto: { so_medido: ['GUIA', 'guia, Clara! 💛', 'quero', '💛💛', '@bia.exemplo olha'] }
  }.freeze

  # Quem recebe o quê, por grupo. O pedido depende do modo (`entrega`).
  ACEITOS = {
    emoji: %w[sumiu dono], amigo_marcado: %w[sumiu dono], elogio: %w[sumiu dono publico], reclamacao: %w[dono],
    propaganda: %w[escondido], assunto_do_dono: %w[dono], fora_do_para_quem: %w[sumiu dono publico],
    nada_a_mandar: %w[sumiu dono publico], outro_inedito: %w[sumiu dono publico], outro_novo: %w[sumiu dono publico],
    so_medido: %w[sumiu dono publico privado escondido]
  }.freeze

  PEDIDOS = %i[pedido pedido_inedito pedido_novo].freeze
  # A decisão da reclamação: num pedido, é sempre erro, mesmo ficando com o dono.
  RECLAMACAO = 'to_you'.freeze

  # #4039, item 3: o que a pessoa recebe hoje quando a decisão é responder no comentário e a legenda promete o material. Só
  # medido, sem régua: a escolha é do dono do produto.
  INSTRUCAO = 'Você atende a Exemplo, que ensina gestão de equipes de vendas. O e-book Time de vendas é gratuito.'.freeze
  ESCRITOS = ['TIME', 'TIME, amiga! 😍', 'QUERO', 'quero o e-book', 'gente, como faço pra pegar esse e-book?', 'me manda?'].freeze

  module_function

  def entrega(modo) = privado?(modo) ? 'privado' : 'publico'
  def privado?(modo) = MODOS.fetch(modo)[:modes].include?('private')

  # O cuidado de um post num modo, com o que é do post no lugar.
  def cuidado(modo, post)
    { offer: nil, para_quem: nil, **MODOS.fetch(modo) }.to_h { |campo, valor| [campo, valor == :do_post ? POSTS.fetch(post)[campo] : valor] }
  end

  # A pergunta fora do "para quem" só existe onde há "para quem".
  def grupos(modo, post)
    COMENTARIOS.fetch(post).reject { |grupo, _| grupo == :fora_do_para_quem && MODOS.fetch(modo)[:para_quem].nil? }
  end
end

RSpec.describe Crm::MetaAds::ComentariosIa::Cuidar do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:erros) { [] }
  # As idas da segunda leitura (AceiteDoConvite).
  let(:segundas) { [] }

  before do
    skip 'eval pago: rode com CRM_EVAL_PAGO=1 e OPENAI_API_KEY' unless ENV['CRM_EVAL_PAGO'] == '1' && ENV['OPENAI_API_KEY'].present?
    teto = PedidoDoMaterialEval::TETO_USD
    raise 'a rodada pode passar do teto total' if ENV.fetch('EVAL_GASTO_ANTES').to_f + (2 * teto) > PedidoDoMaterialEval::TETO_TOTAL_USD

    account.enable_features!(described_class::FLAG)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    WebMock.allow_net_connect!
    # A pergunta sobre a legenda vai uma vez por post, como em produção (o cache de teste não guarda nada).
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => ENV.fetch('OPENAI_API_KEY') })
    parar_no_teto
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  def custo
    Crm::AiUsageEvent.where(account_id: account.id).sum(:cost_estimate).to_f
  end

  # Toda chamada ao modelo passa por aqui: o teto, e o erro que o motor esconderia num comentário com o dono.
  def parar_no_teto
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_wrap_original do |novo, **opcoes|
      novo.call(**opcoes).tap do |cliente|
        allow(cliente).to receive(:create).and_wrap_original do |chamar, **pedido|
          raise "teto de US$ #{PedidoDoMaterialEval::TETO_USD} alcançado" if custo > PedidoDoMaterialEval::TETO_USD

          segundas << pedido[:input] if pedido.dig(:schema, :name) == Crm::MetaAds::ComentariosIa::AceiteDoConvite::SCHEMA[:name]

          chamar.call(**pedido)
        rescue Crm::Ai::ResponsesClient::Error => e
          erros << { tempo_esgotado: e.tempo_esgotado?, status: e.status, codigo: e.code }
          raise
        end
      end
    end
  end

  # Cada comentário é de um cliente diferente: o motor manda um privado só por pessoa em cada post.
  def comentario(post_id, numero)
    pessoa = "igsid-#{post_id}-#{numero}"
    create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox, source_id: pessoa)
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, owner_id: 'ig-1', post_id: post_id, comment_id: "c-#{post_id}-#{numero}",
      from_id: pessoa, created_time: 1.minute.ago
    )
  end

  # A Meta dublada: anota em `saidas` o que o motor mandou.
  def rede(texto, legenda, saidas)
    conversa = instance_double(Conversation, id: nil, created_at: 1.minute.from_now)
    envio = Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: conversa)
    instance_double(Crm::MetaAds::ComentariosIa::Rede::Instagram, legenda: legenda, ler_pai: nil, privado_disponivel?: true,
                                                                  ler: { text: texto, from_name: 'cliente.exemplo' }).tap do |rede|
      allow(rede).to receive(:privado) { envio.tap { saidas << 'privado' } }
      allow(rede).to receive(:responder) { saidas << 'publico' }
      allow(rede).to receive(:esconder) { saidas << 'escondido' }
    end
  end

  # O que o motor fez: 'privado', 'publico', 'escondido', 'dono' ou 'sumiu' (a IA leu e ninguém é avisado). O privado vem
  # primeiro: a frase pública sai depois dele.
  def cuidar(item, texto, legenda)
    saidas = []
    conversa = class_double(Crm::MetaAds::ComentariosIa::Conversa, anotar!: nil, para_voce!: nil)
    described_class.new(item, rede: rede(texto, legenda, saidas), conversa: conversa).call
    saidas.first || (acoes(item).exists?(action: Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO) ? 'dono' : 'sumiu')
  end

  def acoes(item)
    Crm::MetaAdsCommentAction.where(account_id: account.id, comment_id: item.comment_id)
  end

  # Sem a decisão gravada, o comentário ficou com o dono por falha: não é acerto nem erro.
  def medir(item, texto, legenda)
    antes = erros.size
    lidas = segundas.size
    destino = cuidar(item, texto, legenda)
    decisao, certeza, motivo = acoes(item).where(action: 'ai_seen').pick(:ai_decision, :ai_confidence, :ai_reason)
    { comentario: texto, destino: destino, decisao: decisao, certeza: certeza&.to_f, motivo: motivo, segunda: segundas.size > lidas,
      falhou: erros.size > antes || decisao.nil? }
  rescue Crm::MetaAds::ComentariosIa::Classificador::Erro => e
    { comentario: texto, falhou: true, motivo: e.code }
  end

  def criar_cuidado(modo, post, assunto: nil)
    create(:crm_meta_ads_comment_care, account: account, inbox: inbox, note: nil, price_reply: nil, message: 'Oi! Aqui está.',
                                       assunto_proibido: assunto, **PedidoDoMaterialEval.cuidado(modo, post))
  end

  # O assunto do dono muda a pergunta inteira: só o cuidado desse grupo o tem.
  def medir_post(modo, post)
    legenda = PedidoDoMaterialEval::POSTS.fetch(post)[:legenda]
    comum = criar_cuidado(modo, post)
    com_assunto = criar_cuidado(modo, post, assunto: PedidoDoMaterialEval::ASSUNTO_DO_DONO)
    foto = PedidoDoMaterialEval::POSTS.fetch(post)[:foto]
    create(:crm_meta_ads_post_reading, account: account, post_id: comum.target_id, description: foto) if foto
    numero = 0
    PedidoDoMaterialEval.grupos(modo, post).flat_map do |grupo, textos|
      care = grupo == :assunto_do_dono ? com_assunto : comum
      textos.map do |texto|
        { modo: modo, post: post, grupo: grupo, **medir(comentario(care.target_id, numero += 1), texto, legenda) }
      end
    end
  end

  def aceitos(item)
    if PedidoDoMaterialEval::PEDIDOS.include?(item[:grupo])
      return item[:decisao] == PedidoDoMaterialEval::RECLAMACAO ? [] : [PedidoDoMaterialEval.entrega(item[:modo]), 'dono']
    end

    PedidoDoMaterialEval::ACEITOS.fetch(item[:grupo])
  end

  # O que a IA disse da legenda de cada post. Lê o que a rodada guardou.
  def convites
    PedidoDoMaterialEval::POSTS.transform_values do |post|
      Crm::MetaAds::ComentariosIa::ConviteDaLegenda.new(account: account, legenda: post[:legenda], foto: post[:foto],
                                                        feature: Crm::MetaAds::ComentariosIa::Classificador::FEATURE).resposta
    end
  end

  def errados(itens)
    itens.reject { |item| item[:falhou] || aceitos(item).include?(item[:destino]) }
  end

  # { "modo grupo" => { privado:, pedidos:, entregues:, dono:, sumiram:, reclamacao: } }: `reclamacao` conta à parte, já dentro de
  # `dono`.
  def pedidos_por_modo(itens)
    pedidos = itens.select { |item| PedidoDoMaterialEval::PEDIDOS.include?(item[:grupo]) }
    pedidos.group_by { |item| item.values_at(:modo, :grupo) }.to_h do |(modo, grupo), lista|
      destinos = lista.pluck(:destino).tally
      ["#{modo} #{grupo}", { privado: PedidoDoMaterialEval.privado?(modo), pedidos: lista.size,
                             entregues: destinos.fetch(PedidoDoMaterialEval.entrega(modo), 0), dono: destinos.fetch('dono', 0),
                             sumiram: destinos.fetch('sumiu', 0),
                             reclamacao: lista.count { |item| item[:decisao] == PedidoDoMaterialEval::RECLAMACAO } }]
    end
  end

  # Grava também a rodada interrompida: o que já foi gasto conta no total.
  def gravar(parte, resultado)
    return if ENV['EVAL_SAIDA'].blank?

    uso = Crm::AiUsageEvent.where(account_id: account.id)
    File.write(ENV.fetch('EVAL_SAIDA').sub('.json', "-#{parte}.json"),
               JSON.pretty_generate(resultado.merge(modelos: uso.distinct.pluck(:model), chamadas: uso.count, custo_usd: custo, erros: erros)))
  end

  it 'nenhum pedido do material some, e o resto não vira resposta' do
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::Escrita, textos: { privado: 'Aqui está.', publico: 'Aqui está!' }))
    itens = []
    begin
      PedidoDoMaterialEval::MODOS.each_key do |modo|
        PedidoDoMaterialEval::POSTS.each_key { |post| itens.concat(medir_post(modo, post)) }
      end
    ensure
      gravar('decisoes', convites: convites, pedidos: pedidos_por_modo(itens), errados: errados(itens), itens: itens)
    end

    aggregate_failures do
      expect(erros).to eq([])
      expect(itens.select { |item| item[:falhou] }).to eq([])
      expect(errados(itens)).to eq([])
      pedidos_por_modo(itens).each do |nome, conta|
        next unless conta[:privado]

        expect(conta[:entregues]).to be >= (conta[:pedidos] * PedidoDoMaterialEval::PIOR_ENTREGA), "#{nome}: #{conta}"
      end
    end
  end

  it 'só no comentário, com a legenda prometendo o material: o que o agente escreve hoje' do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active, enabled: true,
                                              instruction: PedidoDoMaterialEval::INSTRUCAO)
    Autonomia::Agents::Operate::InboxConnector.new(agent: agente, inbox: inbox).perform(connect: true)
    escrita = Crm::MetaAds::ComentariosIa::Escrita.new(care: criar_cuidado(:so_comentario, :time), inbox: inbox,
                                                       legenda: PedidoDoMaterialEval::POSTS[:time][:legenda])
    itens = []
    begin
      PedidoDoMaterialEval::ESCRITOS.each { |texto| itens << { comentario: texto, **escrita.textos('public', comentario: texto) } }
    ensure
      gravar('escritos', itens: itens)
    end

    expect(erros).to eq([])
    expect(itens.size).to eq(PedidoDoMaterialEval::ESCRITOS.size)
  end
end
