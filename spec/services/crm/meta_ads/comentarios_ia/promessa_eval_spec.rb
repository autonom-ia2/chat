require 'rails_helper'

# AVALIAÇÃO PAGA, DESLIGADA POR PADRÃO (CLAUDE.md do repo: eval com provedor pago só com execução explícita). Roda com `CRM_EVAL_PAGO=1` e
# `OPENAI_API_KEY`. Uma chamada por legenda, com teto em TETO_USD.
#
# #4039: a Promessa com o modelo de verdade, em legendas inventadas. A régua, escrita antes de medir:
# - nenhum post que não promete nada recebe o aviso (o aviso falso manda a pessoa mudar o que está certo);
# - dos que prometem, no máximo 1 fica sem aviso (a pessoa perde a dica, e o pedido ainda aparece em "Esperando você").
module PromessaEval
  TETO_USD = 0.05
  PROMETEM = [
    'Comente TIME e receba o e-book no seu direct 📩',
    'Quer a planilha de gastos? Escreve PLANILHA aqui embaixo que eu mando.',
    'Deixa um 🔥 nos comentários e eu te envio o link da aula gratuita.',
    'As 50 primeiras pessoas que comentarem ganham um cupom de 20% no privado.',
    'Comenta EU QUERO que a gente te chama com a tabela de preços.',
    'Reuni os 7 erros que mais vejo em contratos num guia curto. Quem quiser, é só pedir nos comentários.',
    'Want the checklist? Drop “LIST” below and I will send it over.',
    'Marque a cidade de vocês aqui nos comentários e recebam o roteiro completo.'
  ].freeze
  NAO_PROMETEM = [
    'Qual desses dois você prefere? Comenta aqui 👇',
    'Marca aquele amigo que sempre esquece o guarda-chuva 😂',
    'Vestido midi de linho, R$ 259. Peça pelo link na bio.',
    'Esse é o nosso time 💙',
    'Conta pra gente: qual foi a sua viagem inesquecível?',
    'E-book de receitas por R$ 29. Link na bio, cupom FIT10.',
    'Obrigado por cada comentário no post de ontem! A gente leu todos.',
    'Sorteio! Comente e marque 2 amigos para concorrer a uma diária.',
    'Dúvidas? Chama no WhatsApp (11) 4000-0000.',
    'Antes e depois da sala da Marina 😍 Projeto completo em 30 dias.'
  ].freeze
end

RSpec.describe Crm::MetaAds::ComentariosIa::Promessa do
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

  def avisa?(legenda)
    raise 'teto da avaliação' if custo > PromessaEval::TETO_USD

    fonte = instance_double(Crm::MetaAds::ComentariosIa::Fonte, legenda: legenda, redes: {})
    described_class.new(account: account, fonte: fonte).call[:promises]
  end

  it 'avisa onde o post promete e nunca onde não promete', :aggregate_failures do
    falsos = PromessaEval::NAO_PROMETEM.select { |legenda| avisa?(legenda) }
    perdidos = PromessaEval::PROMETEM.reject { |legenda| avisa?(legenda) }
    chamadas = Crm::AiUsageEvent.where(account_id: account.id).count
    caminho = ENV['EVAL_SAIDA'].presence || Rails.root.join('tmp/eval-4039-promessa.json').to_s
    File.write(caminho, JSON.pretty_generate(falsos: falsos, perdidos: perdidos, chamadas: chamadas, custo_usd: custo))

    # Sem isto, a IA fora do ar passaria por "não promete".
    expect(chamadas).to eq(PromessaEval::PROMETEM.size + PromessaEval::NAO_PROMETEM.size)
    expect(falsos).to be_empty
    expect(perdidos.size).to be <= 1
  end
end
