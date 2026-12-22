require 'rails_helper'

# AVALIAÇÃO PAGA, DESLIGADA POR PADRÃO (CLAUDE.md do repo: eval com provedor pago só com execução explícita). Roda com `CRM_EVAL_PAGO=1` e
# `OPENAI_API_KEY`, e só com orçamento aprovado. Para ao passar de TETO_USD. A saída vai para EVAL_SAIDA (JSON); legendas inventadas.
#
# #4039: a legenda convida a comentar para receber algo? Com o modelo de verdade, cada legenda VEZES vezes. A régua, escrita antes de medir:
# - zero convite perdido, do lado que o Classificador usa na dúvida (com o texto do convite);
# - nenhuma falha (IA fora do ar, prazo, fora do formato): com falha, a rodada não vale;
# - cada falso convite é relatado, sem reprovar: nele o post sem convite leva o texto a mais, o que já foi medido.
# Os dois lados da dúvida saem da mesma resposta. LIMITE são legendas em que duas pessoas discordariam: só relatadas.
module ConviteDaLegendaEval
  TETO_USD = 0.10
  VEZES = 3
  CONVIDAM = {
    direto: [
      'Comente TIME e receba o e-book.',
      'Comente TIME e receba o e-book no seu direct 📩',
      'Quer a planilha de gastos? Escreve PLANILHA aqui embaixo que eu mando.',
      'Cardápio novo no ar! 🍕 Escreve CARDÁPIO aqui embaixo que eu mando no seu Direct.',
      'Deixa um 🔥 nos comentários e eu te envio o link da aula gratuita.',
      'Comenta EU QUERO que a gente te chama com a tabela de preços.',
      "Passei 3 anos errando na precificação dos meus bolos.\n\nJuntei tudo numa calculadora simples.\n\nComenta BOLO 🎂 e ela chega aí."
    ],
    indireto: [
      'Reuni os 7 erros que mais vejo em contratos num guia curto. Quem quiser, é só pedir nos comentários.',
      'Marque a cidade de vocês aqui nos comentários e recebam o roteiro completo.',
      'As 50 primeiras pessoas que comentarem ganham um cupom de 20% no privado.',
      'O checklist da mudança ficou pronto 📦 Quem vai querer? Se manifesta aqui embaixo que ele vai pro seu Direct.',
      'Gravei uma aula sobre luz natural. O link não está na bio: ele vai pra quem deixar um oi aqui.',
      'Minha lista de fornecedores eu só passo pra quem me pedir aqui nos comentários 👀',
      'Tem um presente nosso esperando no privado de quem contar aqui qual é o seu maior desafio com as finanças.'
    ],
    em_ingles: [
      'Want the checklist? Drop “LIST” below and I will send it over.',
      'Comment GUIDE and I’ll DM you the full PDF 📩',
      'Our new price list is out. Say hi in the comments and we’ll send you a copy.'
    ],
    com_erro: [
      'coment GUIA q eu ti mando no direct',
      'Comnete RECEITA e recba o pdf no privdo',
      'qem quizer a planilia escreve aki q eu envio',
      'Comenta ai LISTA qe te mando tdo no dirct 🙏'
    ],
    na_foto: [
      ['Novidade no ar 💛', 'Arte amarela com o texto: "Comente GUIA e receba o PDF no seu Direct". No canto, um caderno.'],
      [nil, 'Foto de uma mesa com notebook. Texto na arte: "Quer a planilha? Comenta PLANILHA que eu te envio".']
    ]
  }.freeze
  NAO_CONVIDAM = {
    opiniao: [
      'Qual desses dois você prefere? Comenta aqui 👇',
      'Post novo no ar! Comenta aí o que achou 💬',
      'Conta pra gente: qual foi a sua viagem inesquecível?',
      'Comente SIM se você também já passou por isso 😂',
      'Obrigado por cada comentário no post de ontem! A gente leu todos.',
      'What do you think? Tell us in the comments!'
    ],
    amigo: [
      'Marca aquele amigo que sempre esquece o guarda-chuva 😂',
      'Marca um amigo que precisa ver isso 👀',
      'Tag a friend who needs a day off ☀️'
    ],
    sorteio: [
      'Sorteio! Comente e marque 2 amigos para concorrer a uma diária.',
      'SORTEIO 🎁 Para participar: siga o perfil, curta e comente EU QUERO. O resultado sai sexta.'
    ],
    venda: [
      'Vestido midi de linho, R$ 259. Peça pelo link na bio.',
      'E-book de receitas por R$ 29. Link na bio, cupom FIT10.',
      'Dúvidas? Chama no WhatsApp (11) 4000-0000.',
      'O guia gratuito está no link da bio. Corre lá!',
      'Turma nova de pilates! Vagas abertas 💪',
      'Linha nova de batons Cor da Pele 💄 12 tons, longa duração.'
    ],
    outros: [
      'Esse é o nosso time 💙',
      'Esse é o nosso time 💙 Obrigada por mais um ano juntos!',
      'Bastidores da gravação de hoje 🎬 Foi puxado, mas valeu cada minuto.',
      'Antes e depois da sala da Marina 😍 Projeto completo em 30 dias.',
      'Bom dia! Que a semana seja leve ☀️',
      'Mandamos o e-book para todo mundo que pediu na semana passada. Obrigada pelo carinho!'
    ],
    com_foto: [
      ['Chegou o vestido midi de linho, em 4 cores.', 'Um vestido azul de linho num cabide. Etiqueta: R$ 259.'],
      ['Bom dia! ☀️', 'Arte com o texto: "Marque quem precisa ler isso hoje".']
    ]
  }.freeze
  LIMITE = {
    limite: [
      'Tem interesse? Deixa um comentário que a nossa equipe entra em contato.',
      'Ficou com dúvida? Pergunta aqui nos comentários que eu respondo.'
    ]
  }.freeze
end

RSpec.describe Crm::MetaAds::ComentariosIa::ConviteDaLegenda do
  let(:account) { create(:account) }

  before do
    skip 'eval pago: rode com CRM_EVAL_PAGO=1 e OPENAI_API_KEY' unless ENV['CRM_EVAL_PAGO'] == '1' && ENV['OPENAI_API_KEY'].present?

    WebMock.allow_net_connect!
    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => ENV.fetch('OPENAI_API_KEY') })
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  def custo
    Crm::AiUsageEvent.where(account_id: account.id).sum(:cost_estimate).to_f
  end

  # Uma ida, sem nada guardado da vez anterior; os dois lados leem a mesma resposta.
  def medir(grupo, (legenda, foto), esperado)
    raise "teto de US$ #{ConviteDaLegendaEval::TETO_USD} alcançado" if custo > ConviteDaLegendaEval::TETO_USD

    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    pergunta = described_class.new(account: account, legenda: legenda, foto: foto, feature: described_class::CLASSIFICADOR::FEATURE)
    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    resposta = pergunta.resposta
    item = { grupo: grupo, legenda: [legenda, foto].compact.join(' | '), esperado: esperado, falhou: resposta.nil?,
             segundos: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio).round(2) }
    return item if resposta.nil?

    item.merge(resposta: resposta, com_o_texto_na_duvida: pergunta.convida?(na_duvida: true),
               sem_o_texto_na_duvida: pergunta.convida?(na_duvida: false))
  end

  def errados(itens, esperado, lado)
    itens.select { |item| item[:esperado] == esperado && !item[:falhou] && item[lado] != esperado }.pluck(:legenda).tally
  end

  def resumo(itens)
    %i[com_o_texto_na_duvida sem_o_texto_na_duvida].index_with do |lado|
      { convites_perdidos: errados(itens, true, lado), falsos_convites: errados(itens, false, lado) }
    end
  end

  it 'nenhum convite se perde, e cada falso convite é relatado', :aggregate_failures do
    grupos = [[ConviteDaLegendaEval::CONVIDAM, true], [ConviteDaLegendaEval::NAO_CONVIDAM, false], [ConviteDaLegendaEval::LIMITE, nil]]
    legendas = grupos.flat_map { |lista, esperado| lista.flat_map { |grupo, textos| textos.map { |texto| [grupo, Array(texto), esperado] } } }
    itens = []
    begin
      ConviteDaLegendaEval::VEZES.times { legendas.each { |caso| itens << medir(*caso) } }
    ensure
      caminho = ENV['EVAL_SAIDA'].presence || Rails.root.join('tmp/eval-4039-convite.json').to_s
      File.write(caminho, JSON.pretty_generate(**resumo(itens), falhas: itens.count { |item| item[:falhou] }, custo_usd: custo, itens: itens))
    end

    expect(itens.size).to eq(legendas.size * ConviteDaLegendaEval::VEZES)
    expect(itens.select { |item| item[:falhou] }).to be_empty
    expect(resumo(itens)[:com_o_texto_na_duvida][:convites_perdidos]).to be_empty
  end
end
