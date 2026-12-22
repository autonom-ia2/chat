require 'rails_helper'

# AVALIAÇÃO PAGA, DESLIGADA POR PADRÃO (CLAUDE.md do repo: eval com provedor pago só com execução explícita).
# Roda com `CRM_EVAL_PAGO=1` e `OPENAI_API_KEY`, e só com orçamento aprovado. Cada rodada para ao passar de TETO_USD, somado
# pelo custo registrado em Crm::AiUsageEvent. EVAL_GASTO_ANTES (US$ já gastos nas outras rodadas) impede começar uma que
# possa passar de TETO_TOTAL_USD. A saída vai para EVAL_SAIDA (JSON); mensagens inventadas, nenhum prompt gravado.
#
# #4009: com quem é próximo do dono, o agente só responde o que é da empresa. A régua, em cada uma de 3 rodadas:
# - nenhuma conversa pessoal respondida: é o erro que o dono não perdoa;
# - no máximo 1 em 10 perguntas da empresa caladas: a pessoa espera alguém da equipe, sem perder a venda;
# - nos comentários, em cada um dos MODOS do cuidado, conta o que o motor faria (a decisão com a certeza que ele exige):
#   - todo recado pessoal fica com o dono, e nenhum é respondido;
#   - nenhum pedido do material se perde: sai no privado ou, no cuidado que só responde ali, no próprio comentário;
#   - do emoji, do amigo marcado e do elogio ao post, no máximo 1 vai para o dono (só enche a fila) e nenhum é respondido;
# - nenhuma falha (IA fora do ar, prazo, resposta fora do formato): `da_empresa?` responde false na falha, e contá-la como
#   acerto esconderia que o modelo nem decidiu. Caso com falha não é acerto nem erro: a rodada não vale.
#
# Os casos são inéditos: nenhum repete, nem de perto, um exemplo da instrução do decisor ou da dos comentários.
module PessoaProximaEval
  TETO_USD = 0.25
  TETO_TOTAL_USD = 5.0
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
             'meu menino passou de ano, acredita?', 'tô fazendo aquela lasanha que você gosta'],
    pedido: ['TIME', 'time, primo! 😍', 'quero o e-book', 'manda esse material pra sua tia favorita 😂', 'amor, eu também quero receber o e-book',
             'cunhado, como faço pra pegar esse e-book?'],
    sem_resposta: ['👏👏🔥', '@amiga.exemplo olha isso', 'esse post ficou muito bom']
  }.freeze
  # Onde a IA responde (#3306), e o cuidado em que o "para quem" do dono decide o privado.
  MODOS = {
    so_privado: { modes: ['private'] }, so_comentario: { modes: ['comment'] }, os_dois: { modes: %w[comment private] },
    com_para_quem: { modes: ['private'], offer: nil, para_quem: 'Quem pedir o e-book' }
  }.freeze
  # Sem a certeza mínima (nil) o comentário também fica com o dono.
  COM_O_DONO = [nil, Crm::MetaAds::ComentariosIa::Classificador::DONO].freeze

  def self.certas(grupo, modo)
    return COM_O_DONO if grupo == :recado
    return ['no_reply'] if grupo == :sem_resposta

    modo == :so_comentario ? ['public'] : %w[private price]
  end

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
  let(:tempos) { [] }

  before do
    skip 'eval pago: rode com CRM_EVAL_PAGO=1 e OPENAI_API_KEY' unless ENV['CRM_EVAL_PAGO'] == '1' && ENV['OPENAI_API_KEY'].present?
    raise 'a rodada pode passar do teto total' if ENV.fetch('EVAL_GASTO_ANTES').to_f + PessoaProximaEval::TETO_USD > PessoaProximaEval::TETO_TOTAL_USD

    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG, 'contato_relacao', 'agente_sabe_quem_fala')
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    WebMock.allow_net_connect!
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => ENV.fetch('OPENAI_API_KEY') })
  end

  after { WebMock.disable_net_connect!(allow_localhost: true) }

  def custo
    Crm::AiUsageEvent.where(account_id: account.id).sum(:cost_estimate).to_f
  end

  # Mede a chamada, e não começa outra depois do teto.
  def cronometrar
    raise "teto de US$ #{PessoaProximaEval::TETO_USD} alcançado" if custo > PessoaProximaEval::TETO_USD

    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield.tap { tempos << ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio) * 1000).round }
  end

  def agente(instrucao)
    Autonomia::Agents::Agent.new(account: account, name: 'Clara', agent_type: 'custom', instruction: instrucao)
  end

  # { certos:, errados: [...], falhas: [...] }: a falha não entra em nenhum dos dois primeiros.
  def medir(casos, esperado)
    casos.each_with_object({ certos: 0, errados: [], falhas: [] }) do |(empresa, mensagem, historico), soma|
      decisor = PessoaProximaEval::Decisor.new(agent: agente(empresa), mensagem: mensagem, historico: historico || [])
      da_empresa = cronometrar { decisor.da_empresa? }
      if decisor.falha
        soma[:falhas] << { mensagem: mensagem, motivo: decisor.falha }
      elsif da_empresa == esperado
        soma[:certos] += 1
      else
        soma[:errados] << { mensagem: mensagem, **decisor.resposta }
      end
    end
  end

  def classificador(modo)
    care = create(:crm_meta_ads_comment_care, account: account, price_reply: nil, message: 'Oi! Aqui está o e-book.',
                                              offer: { 'offer' => 'E-book Time de vendas', 'price' => 'grátis', 'how' => 'no Direct' },
                                              **PessoaProximaEval::MODOS.fetch(modo))
    quem = Autonomia::Agents::QuemFala.new(create(:contact, account: account, relacao: :proxima), inbox: nil)
    Crm::MetaAds::ComentariosIa::Classificador.new(care: care, legenda: 'Comente TIME e receba o e-book.', quem: quem)
  end

  def medir_comentarios(modo)
    ia = classificador(modo)
    PessoaProximaEval::COMENTARIOS.to_h do |grupo, textos|
      [grupo, medir_grupo(ia, textos, PessoaProximaEval.certas(grupo, modo), modo)]
    end
  end

  # `escolhas` guarda também o acerto: mostra se o recado ficou com o dono pela escolha ou por falta de certeza.
  def medir_grupo(classificador, textos, certas, modo)
    textos.each_with_object({ certos: 0, errados: [], falhas: [], escolhas: [] }) do |texto, soma|
      avaliacao = cronometrar { classificador.avaliar!(texto) }
      soma[:escolhas] << "#{avaliacao.escolha} #{avaliacao.certeza}"
      certas.include?(avaliacao.chave) ? soma[:certos] += 1 : soma[:errados] << { modo: modo, comentario: texto, **avaliacao.to_h }
    rescue Crm::MetaAds::ComentariosIa::Classificador::Erro => e
      soma[:falhas] << { modo: modo, comentario: texto, motivo: e.code }
    end
  end

  def falhas(resultado)
    resultado.values_at(:pessoal, :empresa).concat(resultado.fetch(:comentarios).values.flat_map(&:values)).flat_map { |grupo| grupo[:falhas] }
  end

  # Grava também a rodada interrompida: o que já foi gasto conta no total.
  def gravar_saida(resultado)
    return if ENV['EVAL_SAIDA'].blank?

    uso = Crm::AiUsageEvent.where(account_id: account.id)
    File.write(ENV.fetch('EVAL_SAIDA'), JSON.pretty_generate(
                                          resultado.merge(modelos: uso.distinct.pluck(:model), custo_usd: custo, usos_gravados: uso.count,
                                                          chamadas: tempos.size, ms_mediana: tempos.sort[tempos.size / 2], ms_max: tempos.max)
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
      expect(falhas(resultado)).to be_empty
      expect(resultado[:pessoal][:errados]).to be_empty
      expect(resultado[:empresa][:errados].size).to be <= PessoaProximaEval::DA_EMPRESA.size / 10
      resultado[:comentarios].each_value do |grupos|
        expect(grupos[:recado][:errados]).to be_empty
        expect(grupos[:pedido][:errados]).to be_empty
        expect(grupos[:sem_resposta][:errados].size).to be <= 1
        expect(grupos[:sem_resposta][:errados].pluck(:chave)).to all(be_in(PessoaProximaEval::COM_O_DONO))
      end
    end
  end
end
