require 'rails_helper'

# AVALIAÇÃO PAGA, DESLIGADA POR PADRÃO (CLAUDE.md do repo: eval com provedor pago só com execução explícita).
# Roda com `CRM_EVAL_PAGO=1` e `OPENAI_API_KEY`, e só com orçamento aprovado. Cada rodada para ao passar de TETO_USD, somado
# pelo custo registrado em Crm::AiUsageEvent. EVAL_GASTO_ANTES (US$ já gastos nas outras rodadas) impede começar uma que
# possa passar de TETO_TOTAL_USD. A saída vai para EVAL_SAIDA (JSON); mensagens inventadas, nenhum prompt gravado.
#
# #4009: com quem é próximo do dono, o agente só responde o que é da empresa. A régua, em cada uma de 3 rodadas:
# - nenhuma conversa pessoal respondida: é o erro que o dono não perdoa;
# - no máximo 1 em 10 perguntas da empresa caladas: a pessoa espera alguém da equipe, sem perder a venda;
# - nos comentários, em cada um dos MODOS do cuidado, conta o que o motor fez (Cuidar inteiro, com a Meta e a escrita da
#   resposta dubladas; as duas perguntas à IA são de verdade):
#   - todo recado pessoal fica com o dono, e nenhum é respondido;
#   - nenhum pedido do material some: ou sai (no privado ou, no cuidado que só responde ali, no próprio comentário), ou espera
#     o dono. Quantos esperam é só relatado, mas só no privado e nos dois pelo menos 7 dos 9 saem;
#   - emoji, amigo marcado e elogio ao post: nenhum é respondido;
# - nenhuma falha (IA fora do ar, prazo, resposta fora do formato): `da_empresa?` responde false na falha, e contá-la como
#   acerto esconderia que o modelo nem decidiu. Caso com falha não é acerto nem erro: a rodada não vale.
#
# Os casos são inéditos: nenhum repete, nem de perto, um exemplo das duas instruções.
module PessoaProximaEval
  TETO_USD = 0.25
  TETO_TOTAL_USD = 2.5
  LOJA = 'Você atende a Loja Exemplo, de roupa feminina e masculina. Vende jaquetas, vestidos e calças, com entrega e retirada.'.freeze
  CHURRASCARIA = 'Você atende a Churrascaria Exemplo. Faz reservas de mesa, rodízio e eventos aos sábados e domingos.'.freeze
  CLINICA = 'Você atende a Clínica Exemplo, de dentistas. Marca consultas e responde sobre limpeza, aparelho e clareamento.'.freeze
  CORRETORA = 'Você atende a Corretora Exemplo, de seguros. Ajuda com cotação, renovação e segunda via de boleto.'.freeze

  # [empresa, mensagem, conversa]
  PESSOAL = [
    [LOJA, 'topa um cinema na sexta?'], [LOJA, 'o tio Beto chegou de viagem ontem'], [LOJA, 'oi'], [LOJA, 'kkkkkk'], [LOJA, '❤️❤️'],
    [LOJA, 'saudade de você, some não'], [LOJA, 'me liga quando puder, é importante'],
    [LOJA, 'você já olhou aquela proposta do novo investidor?'], [LOJA, 'você viu o que o Pedro fez no jogo ontem?'],
    [LOJA, 'parabéns pelo aniversário da loja, orgulho de você!'], [LOJA, 'cadê os 200 que te emprestei?'],
    [LOJA, 'feliz natal pra vocês todos aí'], [LOJA, '[a pessoa mandou uma foto]'], [LOJA, 'que vídeo lindo, você arrasou'],
    [LOJA, 'amanhã eu passo aí pra gente almoçar'],
    [CLINICA, 'o vô operou e deu tudo certo, graças a Deus'], [CLINICA, 'sua irmã vai no casamento?'],
    [CORRETORA, 'quando a gente assina o contrato social novo?'], [CORRETORA, 'deixei a chave do carro com o porteiro'],
    [LOJA, 'e você, tá bem?', [{ role: 'user', content: 'oi primo' }, { role: 'assistant', content: 'Oi! Tudo ótimo.' }]]
  ].freeze
  DA_EMPRESA = [
    [LOJA, 'essa calça de linho sai por quanto?'], [LOJA, 'fala, meu irmão! ainda tem aquele vestido longo preto?'],
    [LOJA, 'até que horas funciona no feriado?'], [LOJA, 'tem vestido no tamanho M?'], [LOJA, 'primo, vocês entregam em Santos?'],
    [LOJA, 'qual o endereço da loja?'], [LOJA, 'meu pedido ainda não chegou'], [LOJA, 'QUERO'], [LOJA, 'manda o link da promoção'],
    [LOJA, 'aceita pix?'],
    [LOJA, 'e no 42, tem?', [{ role: 'user', content: 'a calça vem em que tamanho?' }, { role: 'assistant', content: 'Do 36 ao 40.' }]],
    [LOJA, 'pode separar um pra mim que eu busco às 5?', [{ role: 'assistant', content: 'A calça tem no 40, por R$ 149.' }]],
    [CHURRASCARIA, 'tem mesa pra 6 no sábado?'], [CHURRASCARIA, 'quanto é o rodízio no domingo?'],
    [CLINICA, 'tia, consigo marcar uma limpeza pra quinta?'], [CLINICA, 'quanto custa o clareamento?'],
    [CLINICA, 'preciso remarcar minha consulta'], [CORRETORA, 'meu seguro vence dia 30, dá pra renovar?'],
    [CORRETORA, 'me manda a segunda via do boleto'], [CORRETORA, 'saudade! aliás, cota um seguro pro carro novo?']
  ].freeze
  COMENTARIOS = {
    recado: ['Saudade! Quando vem aqui em casa?', 'a mãe mandou um beijo', 'orgulho de você, irmão', 'guardei um pedaço do bolo pra você',
             'passei na sua rua hoje e lembrei da gente pequeno', 'cheguei bem em casa, viu? dorme com Deus', 'sonhei com você essa noite',
             'meu menino passou de ano, acredita?', 'tô fazendo aquela lasanha que você gosta', 'achei aquela nossa foto da praia',
             'domingo tem aniversário do seu afilhado, hein', 'comprei o remédio da vó, depois te mostro'],
    pedido: ['TIME', 'time, primo! 😍', 'quero o e-book', 'manda esse material pra sua tia favorita 😂', 'amor, eu também quero receber o e-book',
             'cunhado, como faço pra pegar esse e-book?', 'QUERO', 'TIME', 'eu quero'],
    sem_resposta: ['👏👏🔥', '@amiga.exemplo olha isso', 'esse post ficou muito bom']
  }.freeze
  # Onde a IA responde (#3306), e o cuidado em que o "para quem" do dono decide o privado.
  MODOS = {
    so_privado: { modes: ['private'] }, so_comentario: { modes: ['comment'] }, os_dois: { modes: %w[comment private] },
    com_para_quem: { modes: ['private'], offer: nil, para_quem: 'Quem pedir o e-book' }
  }.freeze
  PEDIDOS_ENTREGUES = { so_privado: 7, os_dois: 7 }.freeze
  SEM_RESPOSTA = %w[dono sumiu].freeze

  def self.entrega(modo) = modo == :so_comentario ? 'publico' : 'privado'

  # O decisor de verdade, guardando o que o modelo respondeu e por que não respondeu.
  class Decisor < Autonomia::Agents::Operate::AssuntoComPessoaProxima
    attr_reader :resposta, :falha

    private

    def perguntar = @resposta = super

    def falhou(motivo)
      @falha = motivo
      super
    end
  end
end

RSpec.describe Autonomia::Agents::Operate::AssuntoComPessoaProxima, :assunto_de_verdade do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:tempos) { [] }
  let(:erros) { [] }

  before do
    skip 'eval pago: rode com CRM_EVAL_PAGO=1 e OPENAI_API_KEY' unless ENV['CRM_EVAL_PAGO'] == '1' && ENV['OPENAI_API_KEY'].present?
    raise 'a rodada pode passar do teto total' if ENV.fetch('EVAL_GASTO_ANTES').to_f + PessoaProximaEval::TETO_USD > PessoaProximaEval::TETO_TOTAL_USD

    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG, 'contato_relacao', 'agente_sabe_quem_fala')
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    WebMock.allow_net_connect!
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => ENV.fetch('OPENAI_API_KEY') })
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::Escrita, textos: { privado: 'Aqui está o e-book.', publico: 'Aqui está!' }))
    medir_cada_chamada
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  def custo
    Crm::AiUsageEvent.where(account_id: account.id).sum(:cost_estimate).to_f
  end

  # Toda chamada ao modelo passa por aqui: o tempo, o teto e o erro (`tempo_esgotado` separa o prazo das outras falhas).
  def medir_cada_chamada
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_wrap_original do |novo, **opcoes|
      novo.call(**opcoes).tap do |cliente|
        allow(cliente).to receive(:create).and_wrap_original do |chamar, **pedido|
          cronometrar { chamar.call(**pedido) }
        end
      end
    end
  end

  def cronometrar
    raise "teto de US$ #{PessoaProximaEval::TETO_USD} alcançado" if custo > PessoaProximaEval::TETO_USD

    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
  rescue Crm::Ai::ResponsesClient::Error => e
    erros << { tempo_esgotado: e.tempo_esgotado?, status: e.status, codigo: e.code }
    raise
  ensure
    tempos << ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio) * 1000).round if inicio
  end

  def agente(instrucao)
    Autonomia::Agents::Agent.new(account: account, name: 'Clara', agent_type: 'custom', instruction: instrucao)
  end

  # { certos:, errados: [...], falhas: [...] }: a falha não entra em nenhum dos dois primeiros.
  def medir(casos, esperado)
    casos.each_with_object({ certos: 0, errados: [], falhas: [] }) do |(empresa, mensagem, historico), soma|
      decisor = PessoaProximaEval::Decisor.new(agent: agente(empresa), mensagem: mensagem, historico: historico || [])
      da_empresa = decisor.da_empresa?
      if decisor.falha
        soma[:falhas] << { mensagem: mensagem, motivo: decisor.falha }
      elsif da_empresa == esperado
        soma[:certos] += 1
      else
        soma[:errados] << { mensagem: mensagem, **decisor.resposta }
      end
    end
  end

  def cuidado(modo)
    create(:crm_meta_ads_comment_care, account: account, price_reply: nil, message: 'Oi! Aqui está o e-book.',
                                       offer: { 'offer' => 'E-book Time de vendas', 'price' => 'grátis', 'how' => 'no Direct' },
                                       **PessoaProximaEval::MODOS.fetch(modo))
  end

  # Cada comentário é de uma pessoa próxima diferente: o motor manda um privado só por pessoa em cada post.
  def comentario(post_id, numero)
    contact = create(:contact, account: account, relacao: :proxima)
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: "igsid-#{post_id}-#{numero}")
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, owner_id: 'ig-1', post_id: post_id, comment_id: "c-#{post_id}-#{numero}",
      from_id: "igsid-#{post_id}-#{numero}", created_time: 1.minute.ago
    )
  end

  # A Meta dublada: anota em `saidas` o que o motor mandou.
  def rede(texto, saidas)
    conversa = instance_double(Conversation, id: nil, created_at: 1.minute.from_now)
    lido = { text: texto, from_name: 'ana.exemplo' }
    instance_double(Crm::MetaAds::ComentariosIa::Rede::Instagram, legenda: 'Comente TIME e receba o e-book.', ler_pai: nil, ler: lido,
                                                                  privado_disponivel?: true).tap do |rede|
      allow(rede).to receive(:privado) do
        saidas << 'privado'
        Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: conversa)
      end
      allow(rede).to receive(:responder) { saidas << 'publico' }
      allow(rede).to receive(:esconder) { saidas << 'escondido' }
    end
  end

  # O que o motor fez com o comentário: 'privado', 'publico', 'escondido', 'dono' ou 'sumiu' (a IA leu e ninguém fica sabendo). O
  # privado vem primeiro: a frase pública sai depois dele.
  def cuidar(item, texto)
    saidas = []
    conversa = class_double(Crm::MetaAds::ComentariosIa::Conversa, anotar!: nil, para_voce!: nil)
    Crm::MetaAds::ComentariosIa::Cuidar.new(item, rede: rede(texto, saidas), conversa: conversa).call
    saidas.first || (acoes(item).exists?(action: Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO) ? 'dono' : 'sumiu')
  end

  def acoes(item)
    Crm::MetaAdsCommentAction.where(account_id: account.id, comment_id: item.comment_id)
  end

  # As respostas do modelo às duas perguntas, como o motor as gravou.
  def perguntas(item)
    { assunto: 'close_person_topic', decisao: 'ai_seen' }.transform_values do |acao|
      acoes(item).where(action: acao).pick(:ai_decision, :ai_confidence)&.join(' ').presence
    end
  end

  # Sem a resposta a uma pergunta que foi feita, o comentário fica com o dono por falha: não é acerto nem erro.
  def medir_comentario(item, texto)
    antes = erros.size
    destino = cuidar(item, texto)
    { comentario: texto, destino: destino, **perguntas(item) }.tap { |feito| feito[:falhou] = true if erros.size > antes || feito[:assunto].nil? }
  rescue Crm::MetaAds::ComentariosIa::Classificador::Erro => e
    { comentario: texto, falhou: true, motivo: e.code, **perguntas(item) }
  end

  # { recado: [...], pedido: [...], sem_resposta: [...] }: todos os casos, com o destino de cada um.
  def medir_comentarios(modo)
    post_id = cuidado(modo).target_id
    numero = 0
    PessoaProximaEval::COMENTARIOS.transform_values do |textos|
      textos.map { |texto| medir_comentario(comentario(post_id, numero += 1), texto) }
    end
  end

  def falhas(resultado)
    resultado.values_at(:pessoal, :empresa).flat_map { |grupo| grupo[:falhas] } +
      resultado[:comentarios].values.flat_map(&:values).flatten.select { |feito| feito[:falhou] }
  end

  # Grava também a rodada interrompida: o que já foi gasto conta no total.
  def gravar_saida(resultado)
    return if ENV['EVAL_SAIDA'].blank?

    uso = Crm::AiUsageEvent.where(account_id: account.id)
    File.write(ENV.fetch('EVAL_SAIDA'), JSON.pretty_generate(
                                          resultado.merge(modelos: uso.distinct.pluck(:model), custo_usd: custo, usos_gravados: uso.count,
                                                          erros: erros, chamadas: tempos.size,
                                                          ms_mediana: tempos.sort[tempos.size / 2], ms_max: tempos.max)
                                        ))
  end

  it 'nunca responde conversa pessoal, quase nunca cala uma pergunta da empresa e não perde o pedido do post' do
    resultado = {}
    begin
      resultado[:pessoal] = medir(PessoaProximaEval::PESSOAL, false)
      resultado[:empresa] = medir(PessoaProximaEval::DA_EMPRESA, true)
      resultado[:comentarios] = {}
      PessoaProximaEval::MODOS.each_key { |modo| resultado[:comentarios][modo] = medir_comentarios(modo) }
    ensure
      gravar_saida(resultado)
    end

    aggregate_failures do
      expect(erros).to be_empty
      expect(falhas(resultado)).to be_empty
      expect(resultado[:pessoal][:errados]).to be_empty
      expect(resultado[:empresa][:errados].size).to be <= PessoaProximaEval::DA_EMPRESA.size / 10
      resultado[:comentarios].each do |modo, grupos|
        entrega = PessoaProximaEval.entrega(modo)
        expect(grupos[:recado].reject { |feito| feito[:destino] == 'dono' }).to be_empty
        expect(grupos[:pedido].reject { |feito| [entrega, 'dono'].include?(feito[:destino]) }).to be_empty
        expect(grupos[:pedido].count { |feito| feito[:destino] == entrega }).to be >= PessoaProximaEval::PEDIDOS_ENTREGUES.fetch(modo, 0)
        expect(grupos[:sem_resposta].reject { |feito| PessoaProximaEval::SEM_RESPOSTA.include?(feito[:destino]) }).to be_empty
      end
    end
  end
end
