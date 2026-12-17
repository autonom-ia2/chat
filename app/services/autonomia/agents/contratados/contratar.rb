# A CORRETORA CONTRATA O AGENTE PRONTO (#3211): nasce um `sdr` com a marca do catálogo, em rascunho e parado ("Falta
# terminar" na tela) até o acesso à seguradora ficar `ok` e a caixa ser escolhida (o `InboxConnector` ativa). A
# instrução gravada é só o retrato do nascimento: a que vale é montada a cada turno (`Contratados::Instrucao`). As
# prontas do modelo (CEP e CPF) entram junto; a base oficial é semeada depois do commit, em segundo plano
# (`SemearBaseJob`), porque passa pela chamada paga de embedding. Uma conta pode contratar várias cópias (uma por
# corretora).
class Autonomia::Agents::Contratados::Contratar
  # A recusa leva o motivo (`indisponivel`, `sem_chave_de_ia`, `nome_agente`, `nome_corretora`, `sobre_corretora`,
  # `horario_equipe`, `comportamento`, `perguntas` ou `marcador`) e o campo da tela que a causou (R14), para a tela
  # destacar o campo. `campo` é nil no `indisponivel` e no `sem_chave_de_ia` (nenhum campo resolve).
  class Recusado < StandardError
    attr_reader :motivo, :campo

    def initialize(motivo, campo: nil)
      @motivo = motivo
      @campo = campo
      super(motivo)
    end
  end

  # Campo da tela => tamanho mínimo e máximo, na ordem em que a tela os mostra (a primeira recusa é a do primeiro campo).
  CAMPOS = {
    'nome_agente' => 1..Autonomia::Agents::Contratados::Instrucao::MAX_NOME,
    'nome_corretora' => 1..Autonomia::Agents::Contratados::Instrucao::MAX_NOME,
    'sobre_corretora' => 0..Autonomia::Agents::Contratados::Instrucao::MAX_SOBRE
  }.freeze

  HORARIO = Autonomia::Agents::HorarioDaEquipe::CHAVE
  # #3505: o jeito de atender, o mesmo par da Lia (#3504): QUANDO o agente usa o que sabe (explica antes de cotar, ou
  # cota e explica se perguntarem), nunca o tom. Nasce no padrão; o contratado de antes, sem ele, lê o padrão.
  COMPORTAMENTO = 'comportamento'.freeze
  COMPORTAMENTOS = Autonomia::Insurance::QuoteAgent::Builder::COMPORTAMENTOS
  COMPORTAMENTO_PADRAO = Autonomia::Insurance::QuoteAgent::Builder::COMPORTAMENTO_PADRAO
  # #3505: as perguntas que a corretora ligou, além do mínimo do modelo (`Contratados::Perguntas`).
  PERGUNTAS = Autonomia::Agents::Contratados::Perguntas::CHAVE

  # A frase de sempre; o modelo pode ter a dele (`usar_quando` no catálogo).
  USAR_QUANDO = {
    'cep' => 'na proposta, para achar o endereço do titular pelo CEP',
    'cpf' => 'na proposta, para conferir cada CPF assim que chegar'
  }.freeze

  # As conferências do Contratar e da troca dos dados (`DadosDaCorretora`). -> os valores limpos, nas chaves da marca.
  # Recusa o primeiro campo fora do tamanho ou com um marcador da instrução dentro (um nome com `$nomeAgente` mudaria o
  # texto que o modelo lê). #3505: o horário da equipe (`HorarioDaEquipe.conferir`) e o jeito de atender (um dos
  # `COMPORTAMENTOS`) entram quando vêm; nil = não veio (quem chama sem eles não grava nem apaga o que está guardado).
  # As perguntas ligadas (`Perguntas.conferir`) também.
  def self.conferir!(account:, modelo:, nome_agente:, nome_corretora:, sobre_corretora:, # rubocop:disable Metrics/ParameterLists
                     horario_equipe: nil, comportamento: nil, perguntas: nil, nomes: true)
    raise Recusado, 'indisponivel' unless Autonomia::Agents::Contratados.liberado?(account, modelo)

    valores = nomes ? nomes_conferidos(nome_agente, nome_corretora, sobre_corretora) : {}
    valores.merge(horario_conferido(horario_equipe)).merge(comportamento_conferido(comportamento))
           .merge(perguntas_conferidas(modelo, perguntas))
  end

  # #3574: `nomes: false` (a troca só do resto, `DadosDaCorretora`) não confere os nomes guardados, que não mudam: um
  # nome antigo fora da regra de hoje não pode travar a troca do horário ou das perguntas.
  def self.nomes_conferidos(nome_agente, nome_corretora, sobre_corretora)
    valores = { 'nome_agente' => nome_agente, 'nome_corretora' => nome_corretora, 'sobre_corretora' => sobre_corretora }
              .transform_values { |valor| valor.to_s.strip }
    CAMPOS.each do |campo, tamanho|
      raise Recusado.new(campo, campo: campo) unless tamanho.cover?(valores[campo].length)
      raise Recusado.new('marcador', campo: campo) if Autonomia::Agents::Contratados::Instrucao.marcador_dentro?(valores[campo])
    end
    valores
  end

  def self.horario_conferido(horario)
    return {} if horario.nil?

    dias = Autonomia::Agents::HorarioDaEquipe.conferir(horario)
    raise Recusado.new(HORARIO, campo: HORARIO) if dias.nil?

    { HORARIO => dias }
  end

  def self.comportamento_conferido(comportamento)
    return {} if comportamento.nil?
    raise Recusado.new(COMPORTAMENTO, campo: COMPORTAMENTO) unless COMPORTAMENTOS.include?(comportamento.to_s)

    { COMPORTAMENTO => comportamento.to_s }
  end

  def self.perguntas_conferidas(modelo, perguntas)
    return {} if perguntas.nil?

    ligadas = Autonomia::Agents::Contratados::Perguntas.conferir(modelo, perguntas)
    raise Recusado.new(PERGUNTAS, campo: PERGUNTAS) if ligadas.nil?

    { PERGUNTAS => ligadas }
  end
  private_class_method :nomes_conferidos, :horario_conferido, :comportamento_conferido, :perguntas_conferidas

  # rubocop:disable Metrics/ParameterLists
  def initialize(account:, user:, modelo:, nome_agente:, nome_corretora:, sobre_corretora:, horario_equipe: nil,
                 comportamento: nil, perguntas: nil)
    @account = account
    @user = user
    @chave = modelo.to_s
    @dados = { nome_agente: nome_agente, nome_corretora: nome_corretora, sobre_corretora: sobre_corretora,
               horario_equipe: horario_equipe, comportamento: comportamento, perguntas: perguntas }
  end
  # rubocop:enable Metrics/ParameterLists

  # Contratar exige a chave de IA da própria conta (`Contratados.disponivel?`): sem ela o agente nasceria para conversar
  # com a chave da instalação. Trocar os dados da corretora (`DadosDaCorretora`) não chama a IA e não a exige.
  def call
    valores = self.class.conferir!(account: @account, modelo: @chave, **@dados)
    raise Recusado, 'sem_chave_de_ia' unless Autonomia::Agents::Contratados.disponivel?(@account, @chave)

    comeco_anterior = Autonomia::Agents::Contratados::Gratis.inicio(@account, @chave)
    agente = ActiveRecord::Base.transaction do
      novo = criar_agente!(valores)
      incluir_prontas!(novo)
      gravar_plano!(comeco_anterior)
      novo
    end
    Autonomia::Agents::Contratados::SemearBaseJob.perform_later(agente.id)
    agente
  end

  private

  def modelo
    Autonomia::Agents::Contratados::MODELOS.fetch(@chave)
  end

  def criar_agente!(valores)
    agente = Autonomia::Agents::Agent.new(
      account: @account, created_by: @user, name: valores['nome_agente'], agent_type: modelo[:agent_type],
      status: :draft, enabled: false, mode: :guided,
      config: { Autonomia::Agents::Contratados::MARCA => { 'modelo' => @chave, COMPORTAMENTO => COMPORTAMENTO_PADRAO }.merge(valores),
                'with_knowledge' => true }.merge(modelo[:conversa])
    )
    agente.instruction = Autonomia::Agents::Contratados::Instrucao.renderizar(agente)
    agente.save!(context: %i[create ativacao])
    agente
  end

  # #3719: a primeira contratação do modelo na conta grava o plano com o preço e os dias da instalação de agora, que
  # não mudam mais, e o começo dos dias grátis (o primeiro contratado do modelo, que pode ser este). A conta liberada
  # pelo super admin nasce com o plano liberado. Recontratar não muda o plano que já existe. Quem já tinha contratado
  # antes do plano existir (`comeco_anterior`) grava o preço que a tela lhe mostrava (`Gratis.preco_sem_plano`).
  def gravar_plano!(comeco_anterior)
    gratis = Autonomia::Agents::Contratados::Gratis
    Autonomia::PlanosDeAgente.comecar!(
      account: @account, agente: @chave, origem: 'contratacao', gratis_desde: gratis.inicio(@account, @chave),
      liberado: Autonomia::Agents::Contratados::Liberacao.liberado?(@account, @chave),
      preco: gratis.preco_sem_plano(@chave, comeco_anterior)
    )
  end

  def usar_quando(fonte)
    modelo.dig(:usar_quando, fonte) || USAR_QUANDO.fetch(fonte)
  end

  # A pronta recusada aqui só acontece com a fonte desligada na conta entre a conferência e o "Incluir": a contratação
  # volta inteira e a tela recebe `indisponivel`. O motivo da recusa vai para o log, que não leva dado da corretora.
  def incluir_prontas!(agente)
    modelo[:prontas].each do |fonte|
      Autonomia::FerramentasProntas::Incluir.new(account: @account, agent: agente, fonte: fonte, user: @user,
                                                 pelo_contratar: true, usar_quando: usar_quando(fonte)).call
    end
  rescue Autonomia::FerramentasProntas::Incluir::Recusado => e
    Rails.logger.warn("[autonomia][contratados] pronta recusada no contratar conta=#{@account.id} motivo=#{e.motivo}")
    raise Recusado, 'indisponivel'
  end
end
